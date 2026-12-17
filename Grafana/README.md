# Grafana: how OTLP is stored in Loki, Mimir and Tempo

Loki stores logs, Mimir stores metrics, Tempo stores traces.

Defaults and conflict rules of all projects: [COMPARISON.md](../COMPARISON.md).

## Worked example: same attribute on several layers

Worked out by reading the source at the commits in `repos.txt`. **Not tested by running it.** Default config. Fields that do not matter here are left out.

### Input

The same input is used in every project README, showing only the signals the project stores. This is simplified OTLP: attributes are plain maps and time is readable text. It is not a payload to send as is.

```json
{
  "resource": {
    "attributes": {
      "service.name": "checkout",
      "service.version": "1.4.2",
      "service.instance.id": "checkout-1",
      "deployment.environment.name": "production",
      "team": "payments"
    }
  },
  "scope": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.version": "0.9.0",
      "team": "platform"
    }
  },
  "logRecord": {
    "time": "2025-10-09T08:53:20Z",
    "severityNumber": 9,
    "severityText": "INFO",
    "body": "cart updated",
    "traceId": "0af7651916cd43dd8448eb211c80319c",
    "spanId": "b7ad6b7169203331",
    "attributes": {
      "service.name": "cart-worker",
      "deployment.environment.name": "staging",
      "team": "cart",
      "order.id": 42
    }
  },
  "span": {
    "name": "POST /cart",
    "kind": "SERVER",
    "traceId": "0af7651916cd43dd8448eb211c80319c",
    "spanId": "b7ad6b7169203331",
    "startTime": "2025-10-09T08:53:20Z",
    "duration": "50ms",
    "attributes": {
      "service.name": "cart-worker",
      "deployment.environment.name": "staging",
      "team": "cart",
      "http.request.method": "POST",
      "http.route": "/cart"
    }
  },
  "metric": {
    "name": "http.server.requests",
    "type": "sum, monotonic, cumulative",
    "unit": "{request}",
    "dataPoint": {
      "value": 42,
      "attributes": {
        "service.name": "cart-worker",
        "deployment.environment.name": "staging",
        "team": "cart",
        "http.request.method": "POST"
      }
    }
  }
}
```

| Key | Resource | Scope | Record |
|---|---|---|---|
| `service.name` | `checkout` | - | `cart-worker` |
| `deployment.environment.name` | `production` | - | `staging` |
| `service.version` | `1.4.2` | `0.9.0` | - |
| `team` | `payments` | `platform` | `cart` |

Why these on the scope: a library can put its own version in `service.version`, and its owning team in `team`. `team` is the only key set on all three.

### Loki (logs)

Index labels:

```json
{
  "service_name": "checkout",
  "service_instance_id": "checkout-1",
  "deployment_environment_name": "production"
}
```

Log line: `cart updated`

Structured metadata, as stored. It is a list, so **names repeat**:

```text
# from the log record
service_name                 = cart-worker
deployment_environment_name  = staging
team                         = cart
order_id                     = 42
severity_number              = 9
severity_text                = INFO
trace_id                     = 0af7651916cd43dd8448eb211c80319c
span_id                      = b7ad6b7169203331
# from the resource
service_version              = 1.4.2
team                         = payments
# from the scope
service_version              = 0.9.0
team                         = platform
scope_name                   = github.com/acme/cart-lib
scope_version                = 0.9.0
# added by Loki
detected_level               = info
```

What a query returns:

| Name in Loki | Value |
|---|---|
| `service_name` | `checkout` (resource) |
| `service_name_extracted` | `cart-worker` (log) |
| `deployment_environment_name` | `production` (resource) |
| `deployment_environment_name_extracted` | `staging` (log) |
| `service_version` | one of `1.4.2`, `0.9.0`: **not certain** |
| `team` | one of `cart`, `payments`, `platform`: **not certain** |

- **Why not certain:** all values are stored, then sorted by name only, and the last one read wins. The sort does not promise to keep the order of equal names.
- Loki does document an order, log over scope over resource, but only in the code that expands attributes later. That needs `-distributor.otlp.defer-attribute-expansion`, which is **off by default**. This example does not use it.

Source: all values appended [otlp.go:369-370](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlp.go#L369-L370), sort [symbols.go:219-220](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/chunkenc/symbols.go#L219-L220), `_extracted` [labels.go:435-447](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L435-L447), documented order [internal_push.go:90-91](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logproto/internal_push.go#L90-L91), flag [config.go:58](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlplabels/config.go#L58)

### Mimir (metrics)

```text
http_server_requests{
  job="checkout", instance="checkout-1",
  service_name="cart-worker", deployment_environment_name="staging", team="cart",
  http_request_method="POST"
} 42

target_info{
  job="checkout", instance="checkout-1",
  deployment_environment_name="production", service_version="1.4.2", team="payments"
} 1
```

| Key | On the metric | On `target_info` | Lost |
|---|---|---|---|
| `service.name` | `service_name="cart-worker"` | `job="checkout"` (on both) | - |
| `deployment.environment.name` | `staging` | `production` | - |
| `service.version` | - | `1.4.2` | scope `0.9.0` |
| `team` | `cart` | `payments` | scope `platform` |

- Same labels as Prometheus, but **the metric name has no `_total`**, because Mimir adds no suffixes by default.
- Mimir uses a fork of the Prometheus converter. The fork itself was not read, so the labels assume it behaves the same.

Source: [otel.go:690-698](https://github.com/grafana/mimir/blob/bec8ca6986816c9edef27b800ea6e1dff86366e8/pkg/distributor/otel.go#L690-L698), suffix flag [limits.go:469](https://github.com/grafana/mimir/blob/bec8ca6986816c9edef27b800ea6e1dff86366e8/pkg/util/validation/limits.go#L469)

### Tempo (traces)

Stored in separate groups, with names unchanged:

```json
{
  "resource": {
    "attributes": {
      "service.name": "checkout",
      "service.version": "1.4.2",
      "service.instance.id": "checkout-1",
      "deployment.environment.name": "production",
      "team": "payments"
    }
  },
  "instrumentation": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.version": "0.9.0",
      "team": "platform"
    }
  },
  "span": {
    "name": "POST /cart",
    "kind": "server",
    "traceID": "0af7651916cd43dd8448eb211c80319c",
    "spanID": "b7ad6b7169203331",
    "attributes": {
      "service.name": "cart-worker",
      "deployment.environment.name": "staging",
      "team": "cart",
      "http.request.method": "POST",
      "http.route": "/cart"
    }
  }
}
```

What a TraceQL attribute reads:

| Key | `resource.<key>` | `span.<key>` | `instrumentation.<key>` | `.<key>` (no scope) |
|---|---|---|---|---|
| `service.name` | `checkout` | `cart-worker` | - | `cart-worker` |
| `deployment.environment.name` | `production` | `staging` | - | `staging` |
| `service.version` | `1.4.2` | - | `0.9.0` | `1.4.2` |
| `team` | `payments` | `cart` | `platform` | `cart` |

- Nothing is lost, but **`.service.name` and `resource.service.name` give different services**.

Source: [block_traceql.go:271-303](https://github.com/grafana/tempo/blob/589840196ef086221ad39255671533bf9a085d94/tempodb/encoding/vparquet5/block_traceql.go#L271-L303)

### Correlating Loki, Mimir and Tempo

|  | Service from the resource | Service from the record |
|---|---|---|
| Loki | `service_name="checkout"` | `service_name_extracted="cart-worker"` |
| Mimir | `job="checkout"` | `service_name="cart-worker"` |
| Tempo | `resource.service.name = "checkout"` | `span.service.name = "cart-worker"` |

**`service_name` means the resource in Loki but the record in Mimir.** Matching on that label name joins different services when the two values conflict.
