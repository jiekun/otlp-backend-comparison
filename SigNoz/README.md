# SigNoz: how OTLP is stored

This covers the SigNoz OTel Collector, which writes to ClickHouse. The write side only.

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

Table `distributed_logs_v2`:

```json
{
  "timestamp": 1760000000000000000,
  "trace_id": "0af7651916cd43dd8448eb211c80319c",
  "span_id": "b7ad6b7169203331",
  "severity_text": "INFO",
  "severity_number": 9,
  "body": "cart updated",
  "resources_string": {
    "service.name": "app(prod)",
    "service.version": "1.0(prod)",
    "service.instance.id": "app-1",
    "deployment.environment.name": "prod",
    "environment": "prod",
    "team": "ops(prod)"
  },
  "scope_name": "github.com/acme/cart-lib",
  "scope_version": "0.9.0",
  "scope_string": {
    "service.name": "app(staging)",
    "service.version": "1.0(staging)",
    "environment": "staging",
    "team": "ops(staging)"
  },
  "attributes_string": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)"
  },
  "attributes_number": {
    "order.id": 42
  }
}
```

### Traces

```json
{
  "trace_id": "0af7651916cd43dd8448eb211c80319c",
  "span_id": "b7ad6b7169203331",
  "name": "POST /cart",
  "kind_string": "Server",
  "duration_nano": 50000000,
  "resources_string": {
    "service.name": "app(prod)",
    "service.version": "1.0(prod)",
    "service.instance.id": "app-1",
    "deployment.environment.name": "prod",
    "environment": "prod",
    "team": "ops(prod)"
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
  "attributes_string": {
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

Table `distributed_time_series_v4`. The value `42` is in `distributed_samples_v4`, linked by fingerprint.

```json
{
  "metric_name": "http.server.requests",
  "env": "",
  "temporality": "Cumulative",
  "unit": "{request}",
  "resource_attrs": {
    "service.name": "app(prod)",
    "service.version": "1.0(prod)",
    "service.instance.id": "app-1",
    "deployment.environment.name": "prod",
    "environment": "prod",
    "team": "ops(prod)"
  },
  "scope_attrs": {
    "service.name": "app(staging)",
    "service.version": "1.0(staging)",
    "environment": "staging",
    "team": "ops(staging)",
    "__scope.name__": "github.com/acme/cart-lib",
    "__scope.version__": "0.9.0",
    "__scope.schema_url__": ""
  },
  "attrs": {
    "service.name": "app(test)",
    "deployment.environment.name": "test",
    "environment": "test",
    "team": "ops(test)",
    "http.request.method": "POST",
    "__temporality__": "Cumulative"
  },
  "labels": {
    "__name__": "http.server.requests",
    "__scope.name__": "github.com/acme/cart-lib",
    "__scope.schema_url__": "",
    "__scope.version__": "0.9.0",
    "__temporality__": "Cumulative",
    "deployment.environment.name": "prod",
    "environment": "prod",
    "http.request.method": "POST",
    "service.instance.id": "app-1",
    "service.name": "app(prod)",
    "service.version": "1.0(prod)",
    "team": "ops(prod)"
  }
}
```

### What you see

| Key | Resource | Scope | Record | Merged metric `labels` |
|---|---|---|---|---|
| `service.name` | `app(prod)` | `app(staging)` | `app(test)` | `app(prod)` |
| `deployment.environment.name` | `prod` | - | `test` | `prod` |
| `environment` | `prod` | `staging` | `test` | `prod` |
| `service.version` | `1.0(prod)` | `1.0(staging)` | - | `1.0(prod)` |
| `team` | `ops(prod)` | `ops(staging)` | `ops(test)` | `ops(prod)` |

- Logs and traces keep every value in its own column.
- Metrics also keep every value, but **the merged `labels` holds only the resource value** for a repeated key.
- **`env` on metrics is empty here.** The code reads only the old name `deployment.environment`, not `deployment.environment.name` or `environment`.
- Which value the SigNoz UI picks for a name without a level was not checked. That code is in another repo.

Source: logs [exporter.go:625-637](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/clickhouselogsexporter/exporter.go#L625-L637), traces [clickhouse_exporter_v3.go:223-287](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/clickhousetracesexporter/clickhouse_exporter_v3.go#L223-L287), merge order [batch.go:115](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/signozclickhousemetrics/batch.go#L115) and [label.go:62-72](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/internal/common/fingerprint/label.go#L62-L72), `env` [exporter.go:987-990](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/signozclickhousemetrics/exporter.go#L987-L990), old name [exporter.go:33](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/signozclickhousemetrics/exporter.go#L33)
