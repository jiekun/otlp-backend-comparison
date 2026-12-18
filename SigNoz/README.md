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
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "environment": "prod",
    "team": "payments"
  },
  "scope_name": "github.com/acme/cart-lib",
  "scope_version": "0.9.0",
  "scope_string": {
    "service.name": "cart-lib",
    "service.version": "0.9.0",
    "environment": "test",
    "team": "platform"
  },
  "attributes_string": {
    "service.name": "cart-worker",
    "deployment.environment.name": "staging",
    "environment": "canary",
    "team": "cart"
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
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "environment": "prod",
    "team": "payments"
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
  "attributes_string": {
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

Table `distributed_time_series_v4`. The value `42` is in `distributed_samples_v4`, linked by fingerprint.

```json
{
  "metric_name": "http.server.requests",
  "env": "",
  "temporality": "Cumulative",
  "unit": "{request}",
  "resource_attrs": {
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "environment": "prod",
    "team": "payments"
  },
  "scope_attrs": {
    "service.name": "cart-lib",
    "service.version": "0.9.0",
    "environment": "test",
    "team": "platform",
    "__scope.name__": "github.com/acme/cart-lib",
    "__scope.version__": "0.9.0",
    "__scope.schema_url__": ""
  },
  "attrs": {
    "service.name": "cart-worker",
    "deployment.environment.name": "staging",
    "environment": "canary",
    "team": "cart",
    "http.request.method": "POST",
    "__temporality__": "Cumulative"
  },
  "labels": {
    "__name__": "http.server.requests",
    "__scope.name__": "github.com/acme/cart-lib",
    "__scope.schema_url__": "",
    "__scope.version__": "0.9.0",
    "__temporality__": "Cumulative",
    "deployment.environment.name": "production",
    "environment": "prod",
    "http.request.method": "POST",
    "service.instance.id": "checkout-1",
    "service.name": "checkout",
    "service.version": "1.4.2",
    "team": "payments"
  }
}
```

### What you see

| Key | Resource | Scope | Record | Merged metric `labels` |
|---|---|---|---|---|
| `service.name` | `checkout` | `cart-lib` | `cart-worker` | `checkout` |
| `deployment.environment.name` | `production` | - | `staging` | `production` |
| `environment` | `prod` | `test` | `canary` | `prod` |
| `service.version` | `1.4.2` | `0.9.0` | - | `1.4.2` |
| `team` | `payments` | `platform` | `cart` | `payments` |

- Logs and traces keep every value in its own column.
- Metrics also keep every value, but **the merged `labels` holds only the resource value** for a repeated key.
- **`env` on metrics is empty here.** The code reads only the old name `deployment.environment`, not `deployment.environment.name` or `environment`.
- Which value the SigNoz UI picks for a name without a level was not checked. That code is in another repo.

Source: logs [exporter.go:625-637](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/clickhouselogsexporter/exporter.go#L625-L637), traces [clickhouse_exporter_v3.go:223-287](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/clickhousetracesexporter/clickhouse_exporter_v3.go#L223-L287), merge order [batch.go:115](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/signozclickhousemetrics/batch.go#L115) and [label.go:62-72](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/internal/common/fingerprint/label.go#L62-L72), `env` [exporter.go:987-990](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/signozclickhousemetrics/exporter.go#L987-L990), old name [exporter.go:33](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/signozclickhousemetrics/exporter.go#L33)
