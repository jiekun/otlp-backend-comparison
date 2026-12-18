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

Both signals go to dataset `app(prod)`, taken from the resource.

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
  "service.name": "app(test)",
  "service.version": "1.0(staging)",
  "service.instance.id": "app-1",
  "deployment.environment.name": "test",
  "environment": "test",
  "team": "ops(test)",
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
  "service.name": "app(test)",
  "service.version": "1.0(staging)",
  "service.instance.id": "app-1",
  "deployment.environment.name": "test",
  "environment": "test",
  "team": "ops(test)",
  "library.name": "github.com/acme/cart-lib",
  "library.version": "0.9.0",
  "http.request.method": "POST",
  "http.route": "/cart"
}
```

### Metrics

**To be confirmed.** No metric translation was found in Husky or Refinery. Husky only checks the headers of a metrics request and writes the success response ([common.go:260-349](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/common.go#L260-L349)), so the conversion runs in Honeycomb's closed backend. We will send the example input to Honeycomb's cloud and write down what is stored.

The Collector's `honeycombmarkerexporter` does not help here: it only creates chart markers from log records and sends no telemetry.

### What you see

| Key | Value kept | Lost |
|---|---|---|
| `service.name` | `app(test)` | `app(staging)`; `app(prod)`, except as the dataset name |
| `deployment.environment.name` | `test` | `prod` |
| `environment` | `test` | `staging`, `prod` |
| `service.version` | `1.0(staging)` (scope) | `1.0(prod)` |
| `team` | `ops(test)` | `ops(staging)`, `ops(prod)` |

- **The dataset says `app(prod)` while the field says `app(test)`.**
- Logs and traces use the same rule, so they still match each other.
- A library's own version replaces the real service version, because the scope beats the resource.

Source: logs [logs.go:97-106](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/logs.go#L97-L106), traces [traces_direct.go:1431-1434](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/traces_direct.go#L1431-L1434), scope names [common.go:421-435](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/common.go#L421-L435), dataset [common.go:447-456](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/common.go#L447-L456)
