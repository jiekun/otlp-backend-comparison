# Elasticsearch: how OTLP is stored

This covers the OTLP endpoint built into Elasticsearch (`/_otlp/v1/logs`, `/traces`, `/metrics`), not the Collector exporter.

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

Index names are `logs-generic.otel-default`, `traces-generic.otel-default` and `metrics-generic.otel-default`.

### Logs

```json
{
  "@timestamp": 1760000000000,
  "severity_number": 9,
  "severity_text": "INFO",
  "trace_id": "0af7651916cd43dd8448eb211c80319c",
  "span_id": "b7ad6b7169203331",
  "data_stream": {
    "type": "logs",
    "dataset": "generic.otel",
    "namespace": "default"
  },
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
  "attributes": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)",
    "order.id": 42
  },
  "body": {
    "text": "cart updated"
  }
}
```

### Traces

```json
{
  "@timestamp": 1760000000000,
  "trace_id": "0af7651916cd43dd8448eb211c80319c",
  "span_id": "b7ad6b7169203331",
  "name": "POST /cart",
  "kind": "Server",
  "duration": 50000000,
  "data_stream": {
    "type": "traces",
    "dataset": "generic.otel",
    "namespace": "default"
  },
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
  "attributes": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)",
    "http.request.method": "POST",
    "http.route": "/cart"
  }
}
```

### Metrics

```json
{
  "@timestamp": 1760000000000,
  "data_stream": {
    "type": "metrics",
    "dataset": "generic.otel",
    "namespace": "default"
  },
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
  "attributes": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)",
    "http.request.method": "POST"
  },
  "unit": "{request}",
  "temporality": "cumulative",
  "metrics": {
    "http.server.requests": 42
  }
}
```

### What you see

The same for all three signals:

| Key | `resource.attributes.<key>` | `scope.attributes.<key>` | `attributes.<key>` | Short name `<key>` |
|---|---|---|---|---|
| `service.name` | `app(prod)` | `app(staging)` | `app(test)` | `app(prod)` |
| `deployment.environment.name` | `prod` | - | `test` | `prod` |
| `environment` | `prod` | `staging` | `test` | `prod` |
| `service.version` | `1.0(prod)` | `1.0(staging)` | - | `1.0(prod)` |
| `team` | `ops(prod)` | `ops(staging)` | `ops(test)` | `ops(prod)` |

- Nothing is lost.
- **The short name reads the resource value**, the opposite of unscoped TraceQL in Tempo.
- The rule is the same for logs, traces and metrics, so the short name is safe for correlation inside Elasticsearch.

Source: logs [LogDocumentBuilder.java:49-74](https://github.com/elastic/elasticsearch/blob/0dd8e85ee1a567ed99703f01daaa7210db690047/x-pack/plugin/otel-data/src/main/java/org/elasticsearch/xpack/oteldata/otlp/docbuilder/LogDocumentBuilder.java#L49-L74), traces [SpanDocumentBuilder.java:50-72](https://github.com/elastic/elasticsearch/blob/0dd8e85ee1a567ed99703f01daaa7210db690047/x-pack/plugin/otel-data/src/main/java/org/elasticsearch/xpack/oteldata/otlp/docbuilder/SpanDocumentBuilder.java#L50-L72), metrics [MetricDocumentBuilder.java:47-79](https://github.com/elastic/elasticsearch/blob/0dd8e85ee1a567ed99703f01daaa7210db690047/x-pack/plugin/otel-data/src/main/java/org/elasticsearch/xpack/oteldata/otlp/docbuilder/MetricDocumentBuilder.java#L47-L79), short name priority [otel@mappings.yaml:24-58](https://github.com/elastic/elasticsearch/blob/0dd8e85ee1a567ed99703f01daaa7210db690047/x-pack/plugin/otel-data/src/main/resources/component-templates/otel%40mappings.yaml#L24-L58)
