# OpenSearch: how OTLP is stored

No OTLP endpoint was found in OpenSearch itself. This covers `opensearchexporter` in the OTel Collector, default mapping `ss4o`.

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

Index `ss4o_logs-default-namespace`:

```json
{
  "@timestamp": "2025-10-09T08:53:20Z",
  "body": "cart updated",
  "severity": {
    "text": "INFO",
    "number": 9
  },
  "traceId": "0af7651916cd43dd8448eb211c80319c",
  "spanId": "b7ad6b7169203331",
  "attributes": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)",
    "order.id": 42,
    "data_stream": {
      "dataset": "default",
      "namespace": "namespace",
      "type": "record"
    }
  },
  "resource": {
    "service.name": "app(prod)",
    "service.version": "1.0(prod)",
    "service.instance.id": "app-1",
    "deployment.environment.name": "prod",
    "environment": "prod",
    "team": "ops(prod)"
  },
  "instrumentationScope": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.name": "app(staging)",
      "service.version": "1.0(staging)",
      "environment": "staging",
      "team": "ops(staging)"
    }
  }
}
```

### Traces

Index `ss4o_traces-default-namespace`:

```json
{
  "@timestamp": "0001-01-01T00:00:00Z",
  "startTime": "2025-10-09T08:53:20Z",
  "endTime": "2025-10-09T08:53:20.05Z",
  "name": "POST /cart",
  "kind": "Server",
  "traceId": "0af7651916cd43dd8448eb211c80319c",
  "spanId": "b7ad6b7169203331",
  "attributes": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)",
    "http.request.method": "POST",
    "http.route": "/cart",
    "data_stream": {
      "dataset": "default",
      "namespace": "namespace",
      "type": "span"
    }
  },
  "resource": {
    "service.name": "app(prod)",
    "service.version": "1.0(prod)",
    "service.instance.id": "app-1",
    "deployment.environment.name": "prod",
    "environment": "prod",
    "team": "ops(prod)"
  },
  "instrumentationScope": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.name": "app(staging)",
      "service.version": "1.0(staging)",
      "environment": "staging",
      "team": "ops(staging)"
    }
  }
}
```

### Metrics

Index `ss4o_metrics-default-namespace`:

```json
{
  "@timestamp": "2025-10-09T08:53:20Z",
  "name": "http.server.requests",
  "unit": "{request}",
  "kind": "SUM",
  "monotonic": true,
  "value@int": 42,
  "serviceName": "app(prod)",
  "attributes": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)",
    "http.request.method": "POST",
    "data_stream": {
      "dataset": "default",
      "namespace": "namespace",
      "type": "metric"
    }
  },
  "resource": {
    "service.name": "app(prod)",
    "service.version": "1.0(prod)",
    "service.instance.id": "app-1",
    "deployment.environment.name": "prod",
    "environment": "prod",
    "team": "ops(prod)"
  },
  "instrumentationScope": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.name": "app(staging)",
      "service.version": "1.0(staging)",
      "environment": "staging",
      "team": "ops(staging)"
    }
  }
}
```

### What you see

| Key | `resource.<key>` | `instrumentationScope.attributes.<key>` | `attributes.<key>` |
|---|---|---|---|
| `service.name` | `app(prod)` | `app(staging)` | `app(test)` |
| `deployment.environment.name` | `prod` | - | `test` |
| `environment` | `prod` | `staging` | `test` |
| `service.version` | `1.0(prod)` | `1.0(staging)` | - |
| `team` | `ops(prod)` | `ops(staging)` | `ops(test)` |

- Nothing is lost. You must always use the full path.
- **Span `@timestamp` is the zero date (year 1).** The exporter has the field but sets it only for logs and metrics. Use `startTime` for spans.
- **Only metrics get a top-level `serviceName`**, taken from the resource. Logs and traces do not.
- `attributes.data_stream` is added by the exporter by default. It was not in the input.
- Elasticsearch uses `resource.attributes.<key>` and `trace_id`; this uses `resource.<key>` and `traceId`. Queries cannot be moved as is.

Source: logs [encoder.go:125-169](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/opensearchexporter/encoder.go#L125-L169), traces [encoder.go:217-295](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/opensearchexporter/encoder.go#L217-L295), metrics [metrics_encoder.go:44-85](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/opensearchexporter/metrics_encoder.go#L44-L85), default index parts [config.go:19-22](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/opensearchexporter/config.go#L19-L22)
