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
      "service.name": "app(prod)",
      "service.version": "1.0(prod)",
      "service.instance.id": "app-1",
      "deployment.environment.name": "prod",
      "environment": "prod",
      "team": "ops(prod)"
    }
  },
  "scope": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.name": "app(staging)",
      "service.version": "1.0(staging)",
      "environment": "staging",
      "team": "ops(staging)"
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
      "service.name": "app(test)",
      "deployment.environment.name": "test",
      "environment": "test",
      "team": "ops(test)",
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
      "service.name": "app(test)",
      "deployment.environment.name": "test",
      "environment": "test",
      "team": "ops(test)",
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
        "service.name": "app(test)",
        "deployment.environment.name": "test",
        "environment": "test",
        "team": "ops(test)",
        "http.request.method": "POST"
      }
    }
  }
}
```

| Key | Resource | Scope | Record |
|---|---|---|---|
| `service.name` | `app(prod)` | `app(staging)` | `app(test)` |
| `deployment.environment.name` | `prod` | - | `test` |
| `environment` | `prod` | `staging` | `test` |
| `service.version` | `1.0(prod)` | `1.0(staging)` | - |
| `team` | `ops(prod)` | `ops(staging)` | `ops(test)` |

Why these on the scope: a shared library can put its own name in `service.name`, its own version in `service.version`, and its owning team and environment in `team` and `environment`.

Three keys are set on all three levels: `service.name`, a well-known key that many backends treat specially, and `team` and `environment`, custom keys that no backend knows.

**Every value names its level:** `prod` means the resource, `staging` the scope and `test` the record. So `app(test)` is the service name from the record, and `ops(prod)` is the team from the resource. `environment` and `deployment.environment.name` follow the same rule; they are different keys.

### Loki (logs)

Index labels:

```json
{
  "service_name": "app(prod)",
  "service_instance_id": "app-1",
  "deployment_environment_name": "prod"
}
```

Log line: `cart updated`

Structured metadata, as stored. It is a list, so **names repeat**:

```text
# from the log record
service_name                 = app(test)
deployment_environment_name  = test
environment                  = test
team                         = ops(test)
order_id                     = 42
severity_number              = 9
severity_text                = INFO
trace_id                     = 0af7651916cd43dd8448eb211c80319c
span_id                      = b7ad6b7169203331
# from the resource
service_version              = 1.0(prod)
environment                  = prod
team                         = ops(prod)
# from the scope
service_name                 = app(staging)
service_version              = 1.0(staging)
environment                  = staging
team                         = ops(staging)
scope_name                   = github.com/acme/cart-lib
scope_version                = 0.9.0
# added by Loki
detected_level               = info
```

What a query returns:

| Name in Loki | Value |
|---|---|
| `service_name` | `app(prod)` (resource) |
| `service_name_extracted` | only one of `app(test)` (log), `app(staging)` (scope) shows: `app(test)` up to 12 fields, else unpredictable |
| `deployment_environment_name` | `prod` (resource) |
| `deployment_environment_name_extracted` | `test` (log) |
| `environment` | only one of `test`, `prod`, `staging` shows: `staging` up to 12 fields, else unpredictable |
| `service_version` | only one of `1.0(prod)`, `1.0(staging)` shows: `1.0(staging)` up to 12 fields, else unpredictable |
| `team` | only one of `ops(test)`, `ops(prod)`, `ops(staging)` shows: `ops(staging)` up to 12 fields, else unpredictable |

This line has 19 metadata fields, so here every "only one of" is unpredictable.

- **Same name several times:** all values are stored, but **a query sees only one**. Each value read overwrites the one before, and filters run after that. [labels.go:413-419](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L413-L419), [pipeline.go:355-368](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/pipeline.go#L355-L368)
  - Values are added in the order log, resource, scope, then sorted by name only, and the last one wins. [otlp.go:369-370](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlp.go#L369-L370), [symbols.go:219](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/chunkenc/symbols.go#L219)
  - **Up to 12 metadata fields on the line, the scope value wins.** This relies on how Go's sort works today, which Go does not promise to keep.
  - **Above 12, the winner is unpredictable.** The example above has 19.
- **Same name as an index label, several times:** the first value read becomes `<name>_extracted` and the others are **dropped**, because the renamed name is then taken. This is the opposite of the rule above. So `service_name_extracted` is the log value `app(test)` up to 12 fields, and the scope's `app(staging)` is gone. [labels.go:435-447](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L435-L447)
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
  job="app(prod)", instance="app-1",
  service_name="app(test)", deployment_environment_name="test", environment="test", team="ops(test)",
  http_request_method="POST"
} 42

target_info{
  job="app(prod)", instance="app-1",
  deployment_environment_name="prod", environment="prod", service_version="1.0(prod)", team="ops(prod)"
} 1
```

| Key | On the metric | On `target_info` | Lost |
|---|---|---|---|
| `service.name` | `service_name="app(test)"` | `job="app(prod)"` (on both) | scope `app(staging)` |
| `deployment.environment.name` | `test` | `prod` | - |
| `environment` | `test` | `prod` | scope `staging` |
| `service.version` | - | `1.0(prod)` | scope `1.0(staging)` |
| `team` | `ops(test)` | `ops(prod)` | scope `ops(staging)` |

- Same labels as Prometheus, but **the metric name has no `_total`**, because Mimir adds no suffixes by default.
- Mimir uses a fork of the Prometheus converter. The fork itself was not read, so the labels assume it behaves the same.

Source: [otel.go:690-698](https://github.com/grafana/mimir/blob/bec8ca6986816c9edef27b800ea6e1dff86366e8/pkg/distributor/otel.go#L690-L698), suffix flag [limits.go:469](https://github.com/grafana/mimir/blob/bec8ca6986816c9edef27b800ea6e1dff86366e8/pkg/util/validation/limits.go#L469)

### Tempo (traces)

Stored in separate groups, with names unchanged:

```json
{
  "resource": {
    "attributes": {
      "service.name": "app(prod)",
      "service.version": "1.0(prod)",
      "service.instance.id": "app-1",
      "deployment.environment.name": "prod",
      "environment": "prod",
      "team": "ops(prod)"
    }
  },
  "instrumentation": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.name": "app(staging)",
      "service.version": "1.0(staging)",
      "environment": "staging",
      "team": "ops(staging)"
    }
  },
  "span": {
    "name": "POST /cart",
    "kind": "server",
    "traceID": "0af7651916cd43dd8448eb211c80319c",
    "spanID": "b7ad6b7169203331",
    "attributes": {
      "service.name": "app(test)",
      "deployment.environment.name": "test",
      "environment": "test",
      "team": "ops(test)",
      "http.request.method": "POST",
      "http.route": "/cart"
    }
  }
}
```

What a TraceQL attribute reads:

| Key | `resource.<key>` | `span.<key>` | `instrumentation.<key>` | `.<key>` (no scope) |
|---|---|---|---|---|
| `service.name` | `app(prod)` | `app(test)` | `app(staging)` | `app(test)` |
| `deployment.environment.name` | `prod` | `test` | - | `test` |
| `environment` | `prod` | `test` | `staging` | `test` |
| `service.version` | `1.0(prod)` | - | `1.0(staging)` | `1.0(prod)` |
| `team` | `ops(prod)` | `ops(test)` | `ops(staging)` | `ops(test)` |

- Nothing is lost, but **`.service.name` and `resource.service.name` give different services**, and `instrumentation.service.name` gives a third.
- The unscoped `.<key>` never reads the scope while the span or resource has the key.

Source: [block_traceql.go:271-303](https://github.com/grafana/tempo/blob/589840196ef086221ad39255671533bf9a085d94/tempodb/encoding/vparquet5/block_traceql.go#L271-L303)

### Correlating Loki, Mimir and Tempo

|  | Service from the resource | Service from the record |
|---|---|---|
| Loki | `service_name="app(prod)"` | `service_name_extracted="app(test)"`, only up to 12 fields |
| Mimir | `job="app(prod)"` | `service_name="app(test)"` |
| Tempo | `resource.service.name = "app(prod)"` | `span.service.name = "app(test)"` |

The scope's `app(staging)` is kept only in Tempo, as `instrumentation.service.name`.

**`service_name` means the resource in Loki but the record in Mimir.** Matching on that label name joins different services when the two values conflict.
