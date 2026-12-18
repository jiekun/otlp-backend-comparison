# OTLP key names and values per vendor

How one OTLP input is stored by each project with default settings. Read from source at the commits in `repos.txt`, not tested by running it. Conflict rules, main findings and source links: [SUMMARY.md](SUMMARY.md).

## Example input

Every table below uses this input. It is simplified OTLP, cut down to the attributes that matter here. `signal` stands for the log record, the metric data point or the span; all three carry the same attributes.

```json
{
  "resource": {
    "attributes": {
      "service.name": "app(prod)",
      "team": "ops(prod)",
      "environment": "prod"
    }
  },
  "scope": {
    "attributes": {
      "service.name": "app(staging)",
      "team": "ops(staging)",
      "environment": "staging"
    }
  },
  "signal": {
    "attributes": {
      "service.name": "app(test)",
      "team": "ops(test)",
      "environment": "test"
    }
  }
}
```

Three keys are set on all three levels. **Every value names its level:** `prod` means the resource, `staging` the scope and `test` the signal. So `app(test)` is the service name from the signal, and `ops(prod)` is the team from the resource.

| Key | Resource | Scope | Signal | What it tests |
|---|---|---|---|---|
| `service.name` | `app(prod)` | `app(staging)` | `app(test)` | a well-known key that many backends treat specially |
| `team` | `ops(prod)` | `ops(staging)` | `ops(test)` | a custom key that no backend knows |
| `environment` | `prod` | `staging` | `test` | another custom key |

Whatever value you see in a table below, the part in brackets (or the whole value, for `environment`) tells you which level it came from.

<details>
<summary>Full input, as used in each project's README</summary>

It adds `service.version` and `deployment.environment.name` (same value rule), scope name and version, IDs, and one log record, span and metric. This is simplified OTLP: attributes are plain maps and time is readable text. It is not a payload to send as is.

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

</details>

## How to read the tables

There is one small table per project. The first column is the input from above. The other columns show how it is stored with default settings, as `key=value`.

- **lost** means the value is not stored as an attribute. If another value took its place, that one is shown after it.
- **Also available as** lists extra names for a value that is already in the main table. `-` means there is none.
- `x['y']` means key `y` inside `x`, whatever the real storage or query syntax is.

## CNCF graduated projects

| Input | Prometheus (metrics) | Fluent Bit to Elasticsearch (logs) | Jaeger with Elasticsearch (traces) |
|---|---|---|---|
| resource `service.name=app(prod)` | `job=app(prod)` | lost | `process.serviceName=app(prod)` |
| resource `team=ops(prod)` | `team=ops(prod)` on `target_info` | lost | `process.tags['team']=ops(prod)` |
| resource `environment=prod` | `environment=prod` on `target_info` | lost | `process.tags['environment']=prod` |
| scope `service.name=app(staging)` | lost | lost | lost |
| scope `team=ops(staging)` | lost | lost | lost |
| scope `environment=staging` | lost | lost | lost |
| signal `service.name=app(test)` | `service_name=app(test)` | lost | `tags['service.name']=app(test)` |
| signal `team=ops(test)` | `team=ops(test)` | lost | `tags['team']=ops(test)` |
| signal `environment=test` | `environment=test` | lost | `tags['environment']=test` |

- Fluent Bit: it has no storage, so it is shown with its Elasticsearch output (`es`). Only the log body and time are stored. Its OTLP output passes everything through and is not compared, see [Fluent/README.md](Fluent/README.md).
- Fluent Bit with extra settings: a short Lua filter can keep all values, each level under its own name (`resource.attributes.team`, `scope.attributes.team`, `attributes.team`). It does not need to know which fields conflict. See [the script](Fluent/README.md#with-extra-settings-keep-every-level).
- Prometheus: dots in names become `_`. The whole scope is dropped.
- Jaeger: shown with Elasticsearch storage. The default in-memory storage and ClickHouse keep the scope values too, see [Jaeger/README.md](Jaeger/README.md).

## Grafana

| Input | Mimir (metrics) | Loki (logs) | Tempo (traces) |
|---|---|---|---|
| resource `service.name=app(prod)` | `job=app(prod)` | `service_name=app(prod)` | `resource.service.name=app(prod)` |
| resource `team=ops(prod)` | `team=ops(prod)` on `target_info` | one value only, see below | `resource.team=ops(prod)` |
| resource `environment=prod` | `environment=prod` on `target_info` | one value only, see below | `resource.environment=prod` |
| scope `service.name=app(staging)` | lost | lost, `service_name_extracted=app(test)` | `instrumentation.service.name=app(staging)` |
| scope `team=ops(staging)` | lost | one value only, see below | `instrumentation.team=ops(staging)` |
| scope `environment=staging` | lost | one value only, see below | `instrumentation.environment=staging` |
| signal `service.name=app(test)` | `service_name=app(test)` | `service_name_extracted=app(test)` | `span.service.name=app(test)` |
| signal `team=ops(test)` | `team=ops(test)` | one value only, see below | `span.team=ops(test)` |
| signal `environment=test` | `environment=test` | one value only, see below | `span.environment=test` |

- Mimir and Loki: dots in names become `_`.
- Loki, **one value only**: all three values are stored, but a query sees only one, without an error. Up to 12 metadata fields on the line it is the scope value (`team=ops(staging)`, `environment=staging`); above 12 it is unpredictable. See [SUMMARY.md](SUMMARY.md#loki).
- Loki, `service_name_extracted`: the opposite rule. The first value read is kept and the scope value is dropped, up to 12 fields. Above 12 it may be `app(staging)` instead.

## Elasticsearch

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `resource.attributes.service.name=app(prod)` | `resource.attributes.service.name=app(prod)` | `resource.attributes.service.name=app(prod)` |
| resource `team=ops(prod)` | `resource.attributes.team=ops(prod)` | `resource.attributes.team=ops(prod)` | `resource.attributes.team=ops(prod)` |
| resource `environment=prod` | `resource.attributes.environment=prod` | `resource.attributes.environment=prod` | `resource.attributes.environment=prod` |
| scope `service.name=app(staging)` | `scope.attributes.service.name=app(staging)` | `scope.attributes.service.name=app(staging)` | `scope.attributes.service.name=app(staging)` |
| scope `team=ops(staging)` | `scope.attributes.team=ops(staging)` | `scope.attributes.team=ops(staging)` | `scope.attributes.team=ops(staging)` |
| scope `environment=staging` | `scope.attributes.environment=staging` | `scope.attributes.environment=staging` | `scope.attributes.environment=staging` |
| signal `service.name=app(test)` | `attributes.service.name=app(test)` | `attributes.service.name=app(test)` | `attributes.service.name=app(test)` |
| signal `team=ops(test)` | `attributes.team=ops(test)` | `attributes.team=ops(test)` | `attributes.team=ops(test)` |
| signal `environment=test` | `attributes.environment=test` | `attributes.environment=test` | `attributes.environment=test` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `service.name=app(prod)` | `service.name=app(prod)` | `service.name=app(prod)` |
| resource `team=ops(prod)` | `team=ops(prod)` | `team=ops(prod)` | `team=ops(prod)` |
| resource `environment=prod` | `environment=prod` | `environment=prod` | `environment=prod` |

> **Query-time shortcut, not stored twice.** `service.name` points to `resource.attributes.service.name`.
>
> - Works for every attribute, not only `service.name`.
> - On conflict: resource first, then scope, then signal.
> - Chosen per index, not per document: if only the signal sets `service.name`, search `attributes.service.name`.

## OpenSearch

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `resource.service.name=app(prod)` | `resource.service.name=app(prod)` | `resource.service.name=app(prod)` |
| resource `team=ops(prod)` | `resource.team=ops(prod)` | `resource.team=ops(prod)` | `resource.team=ops(prod)` |
| resource `environment=prod` | `resource.environment=prod` | `resource.environment=prod` | `resource.environment=prod` |
| scope `service.name=app(staging)` | `instrumentationScope.attributes.service.name=app(staging)` | `instrumentationScope.attributes.service.name=app(staging)` | `instrumentationScope.attributes.service.name=app(staging)` |
| scope `team=ops(staging)` | `instrumentationScope.attributes.team=ops(staging)` | `instrumentationScope.attributes.team=ops(staging)` | `instrumentationScope.attributes.team=ops(staging)` |
| scope `environment=staging` | `instrumentationScope.attributes.environment=staging` | `instrumentationScope.attributes.environment=staging` | `instrumentationScope.attributes.environment=staging` |
| signal `service.name=app(test)` | `attributes.service.name=app(test)` | `attributes.service.name=app(test)` | `attributes.service.name=app(test)` |
| signal `team=ops(test)` | `attributes.team=ops(test)` | `attributes.team=ops(test)` | `attributes.team=ops(test)` |
| signal `environment=test` | `attributes.environment=test` | `attributes.environment=test` | `attributes.environment=test` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `serviceName=app(prod)` | - | - |

> **Stored twice**, as a separate field. Metrics only.

## ClickHouse

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `ResourceAttributes['service.name']=app(prod)` | `ResourceAttributes['service.name']=app(prod)` | `ResourceAttributes['service.name']=app(prod)` |
| resource `team=ops(prod)` | `ResourceAttributes['team']=ops(prod)` | `ResourceAttributes['team']=ops(prod)` | `ResourceAttributes['team']=ops(prod)` |
| resource `environment=prod` | `ResourceAttributes['environment']=prod` | `ResourceAttributes['environment']=prod` | `ResourceAttributes['environment']=prod` |
| scope `service.name=app(staging)` | `ScopeAttributes['service.name']=app(staging)` | `ScopeAttributes['service.name']=app(staging)` | `ScopeAttributes['service.name']=app(staging)` |
| scope `team=ops(staging)` | `ScopeAttributes['team']=ops(staging)` | `ScopeAttributes['team']=ops(staging)` | `ScopeAttributes['team']=ops(staging)` |
| scope `environment=staging` | `ScopeAttributes['environment']=test` | `ScopeAttributes['environment']=test` | `ScopeAttributes['environment']=test` |
| signal `service.name=app(test)` | `Attributes['service.name']=app(test)` | `LogAttributes['service.name']=app(test)` | `SpanAttributes['service.name']=app(test)` |
| signal `team=ops(test)` | `Attributes['team']=ops(test)` | `LogAttributes['team']=ops(test)` | `SpanAttributes['team']=ops(test)` |
| signal `environment=test` | `Attributes['environment']=test` | `LogAttributes['environment']=test` | `SpanAttributes['environment']=test` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `ServiceName=app(prod)` | `ServiceName=app(prod)` | `ServiceName=app(prod)` |

> **Stored twice**, as a separate column. Always the resource value, never the scope or signal one.

## SigNoz

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `resource_attrs['service.name']=app(prod)` | `resources_string['service.name']=app(prod)` | `resources_string['service.name']=app(prod)` |
| resource `team=ops(prod)` | `resource_attrs['team']=ops(prod)` | `resources_string['team']=ops(prod)` | `resources_string['team']=ops(prod)` |
| resource `environment=prod` | `resource_attrs['environment']=prod` | `resources_string['environment']=prod` | `resources_string['environment']=prod` |
| scope `service.name=app(staging)` | `scope_attrs['service.name']=app(staging)` | `scope_string['service.name']=app(staging)` | `scope.attributes.service.name=app(staging)` |
| scope `team=ops(staging)` | `scope_attrs['team']=ops(staging)` | `scope_string['team']=ops(staging)` | `scope.attributes.team=ops(staging)` |
| scope `environment=staging` | `scope_attrs['environment']=test` | `scope_string['environment']=test` | `scope.attributes.environment=staging` |
| signal `service.name=app(test)` | `attrs['service.name']=app(test)` | `attributes_string['service.name']=app(test)` | `attributes_string['service.name']=app(test)` |
| signal `team=ops(test)` | `attrs['team']=ops(test)` | `attributes_string['team']=ops(test)` | `attributes_string['team']=ops(test)` |
| signal `environment=test` | `attrs['environment']=test` | `attributes_string['environment']=test` | `attributes_string['environment']=test` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `labels['service.name']=app(prod)` | - | - |
| resource `team=ops(prod)` | `labels['team']=ops(prod)` | - | - |
| resource `environment=prod` | `labels['environment']=prod` | - | - |

> **Stored twice**: `labels` is one merged copy of all levels, where the resource wins. Metrics only.

## Datadog

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | `service=app(prod)` | `service=app(prod)` | lost, `service=app_test` |
| resource `team=ops(prod)` | lost, not a known name | lost, `team=ops(staging)` | lost, `team=ops(staging)` |
| resource `environment=prod` | lost, not a known name | lost, `environment=staging` | lost, `environment=staging` |
| scope `service.name=app(staging)` | `service.name=app(staging)` | `service.name=app(staging)` | `service.name=app(staging)` |
| scope `team=ops(staging)` | `team=ops(staging)` | `team=ops(staging)` | `team=ops(staging)` |
| scope `environment=staging` | `environment=staging` | `environment=staging` | `environment=staging` |
| signal `service.name=app(test)` | `service.name=app(test)` | lost, `service.name=app(staging)` | `service=app_test` |
| signal `team=ops(test)` | `team=ops(test)` | lost, `team=ops(staging)` | lost, `team=ops(staging)` |
| signal `environment=test` | `environment=test` | lost, `environment=staging` | lost, `environment=staging` |

- **`service` and `service.name` disagree** in every signal. `service` never reads the scope, but the scope's `service.name` is still stored as a plain attribute or tag.
- Metrics: known resource names are kept, often renamed (`service`, `env`, `pod_name`). Scope and signal tags are both sent, so the metric has `service.name`, `team` and `environment` twice each.
- `environment` is not a name Datadog knows, so it does not become `env`.
- Traces: the agent cleans up the span's `service`, so `app(test)` becomes `app_test`: `(` turns into `_` and the trailing `)` is dropped. The `service.name` attribute keeps its value as sent. What the backend does to the other values is unknown.

## Honeycomb

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | to be confirmed | lost, `service.name=app(test)` | lost, `service.name=app(test)` |
| resource `team=ops(prod)` | to be confirmed | lost, `team=ops(test)` | lost, `team=ops(test)` |
| resource `environment=prod` | to be confirmed | lost, `environment=test` | lost, `environment=test` |
| scope `service.name=app(staging)` | to be confirmed | lost, `service.name=app(test)` | lost, `service.name=app(test)` |
| scope `team=ops(staging)` | to be confirmed | lost, `team=ops(test)` | lost, `team=ops(test)` |
| scope `environment=staging` | to be confirmed | lost, `environment=test` | lost, `environment=test` |
| signal `service.name=app(test)` | to be confirmed | `service.name=app(test)` | `service.name=app(test)` |
| signal `team=ops(test)` | to be confirmed | `team=ops(test)` | `team=ops(test)` |
| signal `environment=test` | to be confirmed | `environment=test` | `environment=test` |

- Metrics, **to be confirmed**: Honeycomb's open-source code has no metrics conversion; it runs in the closed backend. We will send the example input to Honeycomb's cloud and fill this column from what is stored.

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | - | `dataset=app(prod)` | `dataset=app(prod)` |

> **Not a field:** the dataset is the place the events are stored in.

## Splunk

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=app(prod)` | lost, `service.name=app(test)` | lost, `service.name=app(test)` | `service.name=app(prod)` |
| resource `team=ops(prod)` | lost, `team=ops(test)` | lost, `team=ops(test)` | `team=ops(prod)` |
| resource `environment=prod` | lost, `environment=test` | lost, `environment=test` | `environment=prod` |
| scope `service.name=app(staging)` | lost, `service.name=app(test)` | lost, `service.name=app(test)` | lost |
| scope `team=ops(staging)` | lost, `team=ops(test)` | lost, `team=ops(test)` | lost |
| scope `environment=staging` | lost, `environment=test` | lost, `environment=test` | lost |
| signal `service.name=app(test)` | `service.name=app(test)` | `service.name=app(test)` | `attributes.service.name=app(test)` |
| signal `team=ops(test)` | `team=ops(test)` | `team=ops(test)` | `attributes.team=ops(test)` |
| signal `environment=test` | `environment=test` | `environment=test` | `attributes.environment=test` |

- This is the Splunk platform through the Collector's `splunk_hec` exporter. It shows what is sent, because Splunk is closed source.
- The scope is never sent. If only the scope sets a key, it is lost with nothing in its place.
- Splunk Observability Cloud is a separate product, see [Splunk/README.md](Splunk/README.md#splunk-observability-cloud).
