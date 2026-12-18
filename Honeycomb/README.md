# Honeycomb: how OTLP is converted

This covers Husky, the Honeycomb library that turns OTLP into events. The closed backend was not read.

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

Both signals go to dataset `checkout`, taken from the resource.

### Logs

```json
{
  "severity": "info",
  "severity_code": 9,
  "severity_text": "INFO",
  "flags": 0,
  "body": "cart updated",
  "meta.signal_type": "log",
  "meta.annotation_type": "span_event",
  "trace.trace_id": "0af7651916cd43dd8448eb211c80319c",
  "trace.parent_id": "b7ad6b7169203331",
  "service.name": "cart-worker",
  "service.version": "0.9.0",
  "service.instance.id": "checkout-1",
  "deployment.environment.name": "staging",
  "environment": "canary",
  "team": "cart",
  "library.name": "github.com/acme/cart-lib",
  "library.version": "0.9.0",
  "order.id": 42
}
```

### Traces

```json
{
  "name": "POST /cart",
  "type": "server",
  "span.kind": "server",
  "duration_ms": 50,
  "status_code": 0,
  "span.num_events": 0,
  "span.num_links": 0,
  "meta.signal_type": "trace",
  "trace.trace_id": "0af7651916cd43dd8448eb211c80319c",
  "trace.span_id": "b7ad6b7169203331",
  "service.name": "cart-worker",
  "service.version": "0.9.0",
  "service.instance.id": "checkout-1",
  "deployment.environment.name": "staging",
  "environment": "canary",
  "team": "cart",
  "library.name": "github.com/acme/cart-lib",
  "library.version": "0.9.0",
  "http.request.method": "POST",
  "http.route": "/cart"
}
```

### Metrics

No metric translation was found in Husky, so there is no example.

### What you see

| Key | Value kept | Lost |
|---|---|---|
| `service.name` | `cart-worker` | `cart-lib`; `checkout`, except as the dataset name |
| `deployment.environment.name` | `staging` | `production` |
| `environment` | `canary` | `test`, `prod` |
| `service.version` | `0.9.0` (scope) | `1.4.2` |
| `team` | `cart` | `platform`, `payments` |

- **The dataset says `checkout` while the field says `cart-worker`.**
- Logs and traces use the same rule, so they still match each other.
- A library's own version replaces the real service version, because the scope beats the resource.

Source: logs [logs.go:97-106](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/logs.go#L97-L106), traces [traces_direct.go:1431-1434](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/traces_direct.go#L1431-L1434), scope names [common.go:421-435](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/common.go#L421-L435), dataset [common.go:447-456](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/common.go#L447-L456)
