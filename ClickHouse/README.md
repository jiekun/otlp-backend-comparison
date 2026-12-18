# ClickHouse: how OTLP is stored

This covers `clickhouseexporter` in the OTel Collector with its default tables.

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

### Logs

Table `otel_logs`:

```json
{
  "Timestamp": "2025-10-09 08:53:20",
  "TraceId": "0af7651916cd43dd8448eb211c80319c",
  "SpanId": "b7ad6b7169203331",
  "SeverityText": "INFO",
  "SeverityNumber": 9,
  "Body": "cart updated",
  "ServiceName": "checkout",
  "ResourceAttributes": {
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "environment": "prod",
    "team": "payments"
  },
  "ScopeName": "github.com/acme/cart-lib",
  "ScopeVersion": "0.9.0",
  "ScopeAttributes": {
    "service.name": "cart-lib",
    "service.version": "0.9.0",
    "environment": "test",
    "team": "platform"
  },
  "LogAttributes": {
    "service.name": "cart-worker",
    "deployment.environment.name": "staging",
    "environment": "canary",
    "team": "cart",
    "order.id": "42"
  }
}
```

### Traces

Table `otel_traces`:

```json
{
  "Timestamp": "2025-10-09 08:53:20",
  "TraceId": "0af7651916cd43dd8448eb211c80319c",
  "SpanId": "b7ad6b7169203331",
  "SpanName": "POST /cart",
  "SpanKind": "Server",
  "Duration": 50000000,
  "ServiceName": "checkout",
  "ResourceAttributes": {
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "environment": "prod",
    "team": "payments"
  },
  "ScopeName": "github.com/acme/cart-lib",
  "ScopeVersion": "0.9.0",
  "ScopeAttributes": {
    "service.name": "cart-lib",
    "service.version": "0.9.0",
    "environment": "test",
    "team": "platform"
  },
  "SpanAttributes": {
    "service.name": "cart-worker",
    "deployment.environment.name": "staging",
    "environment": "canary",
    "team": "cart",
    "http.request.method": "POST",
    "http.route": "/cart"
  }
}
```

### Metrics

Table `otel_metrics_sum`:

```json
{
  "TimeUnix": "2025-10-09 08:53:20",
  "MetricName": "http.server.requests",
  "MetricUnit": "{request}",
  "Value": 42,
  "IsMonotonic": true,
  "ServiceName": "checkout",
  "ResourceAttributes": {
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "environment": "prod",
    "team": "payments"
  },
  "ScopeName": "github.com/acme/cart-lib",
  "ScopeVersion": "0.9.0",
  "ScopeAttributes": {
    "service.name": "cart-lib",
    "service.version": "0.9.0",
    "environment": "test",
    "team": "platform"
  },
  "Attributes": {
    "service.name": "cart-worker",
    "deployment.environment.name": "staging",
    "environment": "canary",
    "team": "cart",
    "http.request.method": "POST"
  }
}
```

### What you see

| Key | `ResourceAttributes['<key>']` | `ScopeAttributes['<key>']` | Record column |
|---|---|---|---|
| `service.name` | `checkout`, also in `ServiceName` | `cart-lib` | `cart-worker` |
| `deployment.environment.name` | `production` | - | `staging` |
| `environment` | `prod` | `test` | `canary` |
| `service.version` | `1.4.2` | `0.9.0` | - |
| `team` | `payments` | `platform` | `cart` |

- Nothing is lost, and all three tables share the same resource and scope columns. `ServiceName` is always the resource value.
- The record column has three names: `LogAttributes`, `SpanAttributes`, `Attributes`.
- `order.id` was a number and becomes the text `"42"`.

Source: logs [exporter_logs.go:150-166](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/clickhouseexporter/exporter_logs.go#L150-L166), traces [exporter_traces.go:151-178](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/clickhouseexporter/exporter_traces.go#L151-L178), metrics [sum_metrics.go:56-80](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/clickhouseexporter/internal/metrics/sum_metrics.go#L56-L80), `ServiceName` [util.go:16-22](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/clickhouseexporter/internal/util.go#L16-L22)
