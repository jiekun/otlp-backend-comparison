# Datadog: how OTLP is converted

This covers the Datadog Agent: what it sends to Datadog, not how the closed backend stores it.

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

### Logs

OTLP logs are off by default in the Agent. This is the result once they are enabled. `attributes` groups the extra fields for reading; the Agent sends them at the top level.

```json
{
  "message": "cart updated",
  "service": "app(prod)",
  "ddtags": "service:app(prod),version:1.0(prod),service.instance.id:app-1,env:prod,otel_source:datadog_agent",
  "attributes": {
    "service.name": "app(staging)",
    "service.version": "1.0(staging)",
    "service.instance.id": "app-1",
    "deployment.environment.name": "prod",
    "environment": "staging",
    "team": "ops(staging)",
    "order.id": 42,
    "status": "INFO",
    "otel.severity_text": "INFO",
    "otel.severity_number": "9",
    "otel.scope.name": "github.com/acme/cart-lib",
    "otel.scope.version": "0.9.0",
    "otel.trace_id": "0af7651916cd43dd8448eb211c80319c",
    "otel.span_id": "b7ad6b7169203331",
    "dd.trace_id": "9532127138774266268",
    "dd.span_id": "13235353014750950193"
  }
}
```

### Traces

```json
{
  "service": "app_test",
  "name": "http.server.request",
  "resource": "POST /cart",
  "type": "web",
  "traceID": 9532127138774266268,
  "spanID": 13235353014750950193,
  "duration": 50000000,
  "meta": {
    "env": "test",
    "version": "1.0(prod)",
    "deployment.environment.name": "test",
    "service.name": "app(staging)",
    "service.version": "1.0(staging)",
    "service.instance.id": "app-1",
    "environment": "staging",
    "team": "ops(staging)",
    "http.method": "POST",
    "http.route": "/cart",
    "span.kind": "server",
    "otel.trace_id": "0af7651916cd43dd8448eb211c80319c",
    "otel.scope.name": "github.com/acme/cart-lib",
    "otel.scope.version": "0.9.0",
    "otel.library.name": "github.com/acme/cart-lib",
    "otel.library.version": "0.9.0",
    "otel.status_code": "Unset"
  }
}
```

The payload around the span also has its own `env`, which is `prod`, from the resource only.

### Metrics

```json
{
  "metric": "http.server.requests",
  "type": "count",
  "tags": [
    "service.name:app(test)",
    "deployment.environment.name:test",
    "environment:test",
    "team:ops(test)",
    "http.request.method:POST",
    "service:app(prod)",
    "version:1.0(prod)",
    "service.instance.id:app-1",
    "env:prod",
    "instrumentation_scope:github.com/acme/cart-lib",
    "instrumentation_scope_version:0.9.0",
    "service.name:app(staging)",
    "service.version:1.0(staging)",
    "environment:staging",
    "team:ops(staging)"
  ]
}
```

The Agent turns cumulative counters into differences, so the value sent is the change since the last point, not `42`. The first point may be skipped.

### What you see

| Key | Logs | Traces | Metrics |
|---|---|---|---|
| service | **`app(prod)`** | **`app_test`**, from `app(test)` | `service:app(prod)` |
| `service.name` | `app(staging)` (scope) | `app(staging)` (scope) | `service.name:app(test)` and `service.name:app(staging)` |
| env | `prod` | **`test`** on the span, `prod` on the payload | `env:prod` and `deployment.environment.name:test` |
| `environment` | `staging` (scope) | `staging` (scope) | `environment:test` and `environment:staging`; `prod` is dropped |
| `service.version` | `1.0(staging)` (scope); tag `version` is `1.0(prod)` | `1.0(staging)` (scope); `version` is `1.0(prod)` | `service.version:1.0(staging)` and `version:1.0(prod)` |
| `team` | `ops(staging)` (scope) | `ops(staging)` (scope) | `team:ops(test)` and `team:ops(staging)`; `ops(prod)` is dropped |

- **The same input gives a different `service` for logs and traces.** Logs use the resource first, traces use the span first. The link between them breaks inside one product.
- **`service` and `service.name` disagree.** The `service` field never reads the scope, but the scope's `service.name` is written as a plain attribute on top. So a log has `service:app(prod)` next to `service.name:app(staging)`, and a span `service:app_test` next to `service.name:app(staging)`.
- `environment` is not a name Datadog knows, so it does not become `env`. It is treated like `team`.
- **The span's `service` is cleaned up:** `app(test)` becomes `app_test`, because `(` and `)` are not allowed in a Datadog service name. The `service.name` attributes and the log and metric values are sent as they are. [transform.go:82](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/trace/transform/transform.go#L82), [normalize.go:81-96](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/trace/traceutil/normalize/normalize.go#L81-L96)
- Lost values: `app(test)` (as `service.name`) and `test` in logs; `app(prod)` in the span itself; `ops(test)` and `ops(prod)` for `team`, and `test` and `prod` for `environment`, in both.
- The scope overwrites the rest in logs and traces, which is easy to miss because the trace code says only that span beats resource.
- What Datadog's closed backend does next, such as merging duplicate tags, is unknown.

Source: logs [transform.go:92-164](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/logs/transform.go#L92-L164), log service [translator.go:79-87](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/logs/translator.go#L79-L87), traces [transform.go:484-566](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/trace/transform/transform.go#L484-L566), span service [lookup_pdata.go:67-72](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/trace/semantics/lookup_pdata.go#L67-L72), payload env [otlp.go:363-364](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/trace/api/otlp.go#L363-L364), metric tags [metrics_translator.go:583-606](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/metrics/metrics_translator.go#L583-L606) and [dimensions.go:97-102](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/metrics/dimensions.go#L97-L102), known names [attributes.go:46-52](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/attributes/attributes.go#L46-L52)
