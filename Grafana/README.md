# Grafana: how OTLP is stored in Loki, Mimir and Tempo

Loki stores logs, Mimir stores metrics, Tempo stores traces.

Defaults and conflict rules of all projects: [SUMMARY.md](../SUMMARY.md). Stored values side by side: [COMPARISON.md](../COMPARISON.md).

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
      "environment": "prod",
      "team": "payments"
    }
  },
  "scope": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.name": "cart-lib",
      "service.version": "0.9.0",
      "environment": "test",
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
      "environment": "canary",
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
      "environment": "canary",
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
        "environment": "canary",
        "team": "cart",
        "http.request.method": "POST"
      }
    }
  }
}
```

| Key | Resource | Scope | Record |
|---|---|---|---|
| `service.name` | `checkout` | `cart-lib` | `cart-worker` |
| `deployment.environment.name` | `production` | - | `staging` |
| `environment` | `prod` | `test` | `canary` |
| `service.version` | `1.4.2` | `0.9.0` | - |
| `team` | `payments` | `platform` | `cart` |

Why these on the scope: a shared library can put its own name in `service.name`, its own version in `service.version`, and its owning team and environment in `team` and `environment`.

Three keys are set on all three levels: `service.name`, a well-known key that many backends treat specially, and `team` and `environment`, custom keys that no backend knows. `environment` is not `deployment.environment.name`: it has its own values, so the two are never mixed up.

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
environment                  = canary
team                         = cart
order_id                     = 42
severity_number              = 9
severity_text                = INFO
trace_id                     = 0af7651916cd43dd8448eb211c80319c
span_id                      = b7ad6b7169203331
# from the resource
service_version              = 1.4.2
environment                  = prod
team                         = payments
# from the scope
service_name                 = cart-lib
service_version              = 0.9.0
environment                  = test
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
| `service_name_extracted` | only one of `cart-worker` (log), `cart-lib` (scope) shows: `cart-worker` up to 12 fields, else unpredictable |
| `deployment_environment_name` | `production` (resource) |
| `deployment_environment_name_extracted` | `staging` (log) |
| `environment` | only one of `canary`, `prod`, `test` shows: `test` up to 12 fields, else unpredictable |
| `service_version` | only one of `1.4.2`, `0.9.0` shows: `0.9.0` up to 12 fields, else unpredictable |
| `team` | only one of `cart`, `payments`, `platform` shows: `platform` up to 12 fields, else unpredictable |

This line has 19 metadata fields, so here every "only one of" is unpredictable.

- **Same name several times:** all values are stored, but **a query sees only one**. Each value read overwrites the one before, and filters run after that. [labels.go:413-419](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L413-L419), [pipeline.go:355-368](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/pipeline.go#L355-L368)
  - Values are added in the order log, resource, scope, then sorted by name only, and the last one wins. [otlp.go:369-370](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlp.go#L369-L370), [symbols.go:219](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/chunkenc/symbols.go#L219)
  - **Up to 12 metadata fields on the line, the scope value wins.** This relies on how Go's sort works today, which Go does not promise to keep.
  - **Above 12, the winner is unpredictable.** The example above has 19.
- **Same name as an index label, several times:** the first value read becomes `<name>_extracted` and the others are **dropped**, because the renamed name is then taken. This is the opposite of the rule above. So `service_name_extracted` is the log value `cart-worker` up to 12 fields, and the scope's `cart-lib` is gone. [labels.go:435-447](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L435-L447)
  - Loki documents another order, log over scope over resource. It applies only with `-distributor.otlp.defer-attribute-expansion`, which is off by default. [internal_push.go:89-91](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logproto/internal_push.go#L89-L91)

Example: one log line stored with `a=1`, `a=2` and `a=3`, where `a=3` is the last one read:

| Query | Result |
|---|---|
| `{...}` | line returned, showing only `a=3` |
| `{...} \| a="3"` | match |
| `{...} \| a="1"` or `{...} \| a="2"` | **no match, and no error or warning** |
| `{...} \| a=~"1\|2"` | no match |
| `{...} \| a!="3"` | line is left out |
| `sum by (a) (count_over_time({...}[5m]))` | counted once, under `a=3` |

To avoid it: rename the attribute before sending (for example to `scope.a`), or drop the levels you do not need with `action: drop` in `otlp_config`.

Source: all values appended [otlp.go:369-370](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlp.go#L369-L370), sort [symbols.go:219-220](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/chunkenc/symbols.go#L219-L220), `_extracted` [labels.go:435-447](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L435-L447), documented order [internal_push.go:90-91](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logproto/internal_push.go#L90-L91), flag [config.go:58](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlplabels/config.go#L58)

### Mimir (metrics)

```text
http_server_requests{
  job="checkout", instance="checkout-1",
  service_name="cart-worker", deployment_environment_name="staging", environment="canary", team="cart",
  http_request_method="POST"
} 42

target_info{
  job="checkout", instance="checkout-1",
  deployment_environment_name="production", environment="prod", service_version="1.4.2", team="payments"
} 1
```

| Key | On the metric | On `target_info` | Lost |
|---|---|---|---|
| `service.name` | `service_name="cart-worker"` | `job="checkout"` (on both) | scope `cart-lib` |
| `deployment.environment.name` | `staging` | `production` | - |
| `environment` | `canary` | `prod` | scope `test` |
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
      "environment": "prod",
      "team": "payments"
    }
  },
  "instrumentation": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.name": "cart-lib",
      "service.version": "0.9.0",
      "environment": "test",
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
      "environment": "canary",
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
| `service.name` | `checkout` | `cart-worker` | `cart-lib` | `cart-worker` |
| `deployment.environment.name` | `production` | `staging` | - | `staging` |
| `environment` | `prod` | `canary` | `test` | `canary` |
| `service.version` | `1.4.2` | - | `0.9.0` | `1.4.2` |
| `team` | `payments` | `cart` | `platform` | `cart` |

- Nothing is lost, but **`.service.name` and `resource.service.name` give different services**, and `instrumentation.service.name` gives a third.
- The unscoped `.<key>` never reads the scope while the span or resource has the key.

Source: [block_traceql.go:271-303](https://github.com/grafana/tempo/blob/589840196ef086221ad39255671533bf9a085d94/tempodb/encoding/vparquet5/block_traceql.go#L271-L303)

### Correlating Loki, Mimir and Tempo

|  | Service from the resource | Service from the record |
|---|---|---|
| Loki | `service_name="checkout"` | `service_name_extracted="cart-worker"`, only up to 12 fields |
| Mimir | `job="checkout"` | `service_name="cart-worker"` |
| Tempo | `resource.service.name = "checkout"` | `span.service.name = "cart-worker"` |

The scope's `cart-lib` is kept only in Tempo, as `instrumentation.service.name`.

**`service_name` means the resource in Loki but the record in Mimir.** Matching on that label name joins different services when the two values conflict.
