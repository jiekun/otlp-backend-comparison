# OTLP key names and values per vendor

How one OTLP input is stored by each project with default settings. Read from source at the commits in `repos.txt`, not tested by running it. Conflict rules, main findings and source links: [SUMMARY.md](SUMMARY.md).

## Example input

Every table below uses this input. It is simplified OTLP, cut down to the attributes that matter here. `signal` stands for the log record, the metric data point or the span; all three carry the same attributes.

```json
{
  "resource": {
    "attributes": {
      "service.name": "checkout",
      "team": "payments",
      "environment": "prod"
    }
  },
  "scope": {
    "attributes": {
      "service.name": "cart-lib",
      "team": "platform",
      "environment": "test"
    }
  },
  "signal": {
    "attributes": {
      "service.name": "cart-worker",
      "team": "cart",
      "environment": "canary"
    }
  }
}
```

Three keys are set on all three levels, each time with a different value:

| Key | Resource | Scope | Signal | What it tests |
|---|---|---|---|---|
| `service.name` | `checkout` | `cart-lib` | `cart-worker` | a well-known key that many backends treat specially |
| `team` | `payments` | `platform` | `cart` | a custom key that no backend knows |
| `environment` | `prod` | `test` | `canary` | another custom key; not `deployment.environment.name` |

The values differ on purpose, so the value you see tells you which level it came from.

<details>
<summary>Full input, as used in each project's README</summary>

It adds `service.version`, `deployment.environment.name`, scope name and version, IDs, and one log record, span and metric. This is simplified OTLP: attributes are plain maps and time is readable text. It is not a payload to send as is.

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

</details>

## How to read the tables

There is one small table per project. The first column is the input from above. The other columns show how it is stored with default settings, as `key=value`.

- **lost** means the value is not stored as an attribute. If another value took its place, that one is shown after it.
- **Also available as** lists extra names for a value that is already in the main table. `-` means there is none.
- `x['y']` means key `y` inside `x`, whatever the real storage or query syntax is.

## CNCF graduated projects

| Input | Prometheus (metrics) | Fluent Bit to Elasticsearch (logs) | Jaeger with Elasticsearch (traces) |
|---|---|---|---|
| resource `service.name=checkout` | `job=checkout` | lost | `process.serviceName=checkout` |
| resource `team=payments` | `team=payments` on `target_info` | lost | `process.tags['team']=payments` |
| resource `environment=prod` | `environment=prod` on `target_info` | lost | `process.tags['environment']=prod` |
| scope `service.name=cart-lib` | lost | lost | lost |
| scope `team=platform` | lost | lost | lost |
| scope `environment=test` | lost | lost | lost |
| signal `service.name=cart-worker` | `service_name=cart-worker` | lost | `tags['service.name']=cart-worker` |
| signal `team=cart` | `team=cart` | lost | `tags['team']=cart` |
| signal `environment=canary` | `environment=canary` | lost | `tags['environment']=canary` |

- Fluent Bit: it has no storage, so it is shown with its Elasticsearch output (`es`). Only the log body and time are stored. Its OTLP output passes everything through and is not compared, see [Fluent/README.md](Fluent/README.md).
- Fluent Bit with extra settings: a short Lua filter can keep all values, each level under its own name (`resource.attributes.team`, `scope.attributes.team`, `attributes.team`). It does not need to know which fields conflict. See [the script](Fluent/README.md#with-extra-settings-keep-every-level).
- Prometheus: dots in names become `_`. The whole scope is dropped.
- Jaeger: shown with Elasticsearch storage. The default in-memory storage and ClickHouse keep the scope values too, see [Jaeger/README.md](Jaeger/README.md).

## Grafana

| Input | Mimir (metrics) | Loki (logs) | Tempo (traces) |
|---|---|---|---|
| resource `service.name=checkout` | `job=checkout` | `service_name=checkout` | `resource.service.name=checkout` |
| resource `team=payments` | `team=payments` on `target_info` | one value only, see below | `resource.team=payments` |
| resource `environment=prod` | `environment=prod` on `target_info` | one value only, see below | `resource.environment=prod` |
| scope `service.name=cart-lib` | lost | lost, `service_name_extracted=cart-worker` | `instrumentation.service.name=cart-lib` |
| scope `team=platform` | lost | one value only, see below | `instrumentation.team=platform` |
| scope `environment=test` | lost | one value only, see below | `instrumentation.environment=test` |
| signal `service.name=cart-worker` | `service_name=cart-worker` | `service_name_extracted=cart-worker` | `span.service.name=cart-worker` |
| signal `team=cart` | `team=cart` | one value only, see below | `span.team=cart` |
| signal `environment=canary` | `environment=canary` | one value only, see below | `span.environment=canary` |

- Mimir and Loki: dots in names become `_`.
- Loki, **one value only**: all three values are stored, but a query sees only one, without an error. Up to 12 metadata fields on the line it is the scope value (`team=platform`, `environment=test`); above 12 it is unpredictable. See [SUMMARY.md](SUMMARY.md#loki).
- Loki, `service_name_extracted`: the opposite rule. The first value read is kept and the scope value is dropped, up to 12 fields. Above 12 it may be `cart-lib` instead.

## Elasticsearch

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `resource.attributes.service.name=checkout` | `resource.attributes.service.name=checkout` | `resource.attributes.service.name=checkout` |
| resource `team=payments` | `resource.attributes.team=payments` | `resource.attributes.team=payments` | `resource.attributes.team=payments` |
| resource `environment=prod` | `resource.attributes.environment=prod` | `resource.attributes.environment=prod` | `resource.attributes.environment=prod` |
| scope `service.name=cart-lib` | `scope.attributes.service.name=cart-lib` | `scope.attributes.service.name=cart-lib` | `scope.attributes.service.name=cart-lib` |
| scope `team=platform` | `scope.attributes.team=platform` | `scope.attributes.team=platform` | `scope.attributes.team=platform` |
| scope `environment=test` | `scope.attributes.environment=test` | `scope.attributes.environment=test` | `scope.attributes.environment=test` |
| signal `service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` |
| signal `team=cart` | `attributes.team=cart` | `attributes.team=cart` | `attributes.team=cart` |
| signal `environment=canary` | `attributes.environment=canary` | `attributes.environment=canary` | `attributes.environment=canary` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `service.name=checkout` | `service.name=checkout` | `service.name=checkout` |
| resource `team=payments` | `team=payments` | `team=payments` | `team=payments` |
| resource `environment=prod` | `environment=prod` | `environment=prod` | `environment=prod` |

> **Query-time shortcut, not stored twice.** `service.name` points to `resource.attributes.service.name`.
>
> - Works for every attribute, not only `service.name`.
> - On conflict: resource first, then scope, then signal.
> - Chosen per index, not per document: if only the signal sets `service.name`, search `attributes.service.name`.

## OpenSearch

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `resource.service.name=checkout` | `resource.service.name=checkout` | `resource.service.name=checkout` |
| resource `team=payments` | `resource.team=payments` | `resource.team=payments` | `resource.team=payments` |
| resource `environment=prod` | `resource.environment=prod` | `resource.environment=prod` | `resource.environment=prod` |
| scope `service.name=cart-lib` | `instrumentationScope.attributes.service.name=cart-lib` | `instrumentationScope.attributes.service.name=cart-lib` | `instrumentationScope.attributes.service.name=cart-lib` |
| scope `team=platform` | `instrumentationScope.attributes.team=platform` | `instrumentationScope.attributes.team=platform` | `instrumentationScope.attributes.team=platform` |
| scope `environment=test` | `instrumentationScope.attributes.environment=test` | `instrumentationScope.attributes.environment=test` | `instrumentationScope.attributes.environment=test` |
| signal `service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` |
| signal `team=cart` | `attributes.team=cart` | `attributes.team=cart` | `attributes.team=cart` |
| signal `environment=canary` | `attributes.environment=canary` | `attributes.environment=canary` | `attributes.environment=canary` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `serviceName=checkout` | - | - |

> **Stored twice**, as a separate field. Metrics only.

## ClickHouse

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `ResourceAttributes['service.name']=checkout` | `ResourceAttributes['service.name']=checkout` | `ResourceAttributes['service.name']=checkout` |
| resource `team=payments` | `ResourceAttributes['team']=payments` | `ResourceAttributes['team']=payments` | `ResourceAttributes['team']=payments` |
| resource `environment=prod` | `ResourceAttributes['environment']=prod` | `ResourceAttributes['environment']=prod` | `ResourceAttributes['environment']=prod` |
| scope `service.name=cart-lib` | `ScopeAttributes['service.name']=cart-lib` | `ScopeAttributes['service.name']=cart-lib` | `ScopeAttributes['service.name']=cart-lib` |
| scope `team=platform` | `ScopeAttributes['team']=platform` | `ScopeAttributes['team']=platform` | `ScopeAttributes['team']=platform` |
| scope `environment=test` | `ScopeAttributes['environment']=test` | `ScopeAttributes['environment']=test` | `ScopeAttributes['environment']=test` |
| signal `service.name=cart-worker` | `Attributes['service.name']=cart-worker` | `LogAttributes['service.name']=cart-worker` | `SpanAttributes['service.name']=cart-worker` |
| signal `team=cart` | `Attributes['team']=cart` | `LogAttributes['team']=cart` | `SpanAttributes['team']=cart` |
| signal `environment=canary` | `Attributes['environment']=canary` | `LogAttributes['environment']=canary` | `SpanAttributes['environment']=canary` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `ServiceName=checkout` | `ServiceName=checkout` | `ServiceName=checkout` |

> **Stored twice**, as a separate column. Always the resource value, never the scope or signal one.

## SigNoz

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `resource_attrs['service.name']=checkout` | `resources_string['service.name']=checkout` | `resources_string['service.name']=checkout` |
| resource `team=payments` | `resource_attrs['team']=payments` | `resources_string['team']=payments` | `resources_string['team']=payments` |
| resource `environment=prod` | `resource_attrs['environment']=prod` | `resources_string['environment']=prod` | `resources_string['environment']=prod` |
| scope `service.name=cart-lib` | `scope_attrs['service.name']=cart-lib` | `scope_string['service.name']=cart-lib` | `scope.attributes.service.name=cart-lib` |
| scope `team=platform` | `scope_attrs['team']=platform` | `scope_string['team']=platform` | `scope.attributes.team=platform` |
| scope `environment=test` | `scope_attrs['environment']=test` | `scope_string['environment']=test` | `scope.attributes.environment=test` |
| signal `service.name=cart-worker` | `attrs['service.name']=cart-worker` | `attributes_string['service.name']=cart-worker` | `attributes_string['service.name']=cart-worker` |
| signal `team=cart` | `attrs['team']=cart` | `attributes_string['team']=cart` | `attributes_string['team']=cart` |
| signal `environment=canary` | `attrs['environment']=canary` | `attributes_string['environment']=canary` | `attributes_string['environment']=canary` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `labels['service.name']=checkout` | - | - |
| resource `team=payments` | `labels['team']=payments` | - | - |
| resource `environment=prod` | `labels['environment']=prod` | - | - |

> **Stored twice**: `labels` is one merged copy of all levels, where the resource wins. Metrics only.

## Datadog

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `service=checkout` | `service=checkout` | lost, `service=cart-worker` |
| resource `team=payments` | lost, not a known name | lost, `team=platform` | lost, `team=platform` |
| resource `environment=prod` | lost, not a known name | lost, `environment=test` | lost, `environment=test` |
| scope `service.name=cart-lib` | `service.name=cart-lib` | `service.name=cart-lib` | `service.name=cart-lib` |
| scope `team=platform` | `team=platform` | `team=platform` | `team=platform` |
| scope `environment=test` | `environment=test` | `environment=test` | `environment=test` |
| signal `service.name=cart-worker` | `service.name=cart-worker` | lost, `service.name=cart-lib` | `service=cart-worker` |
| signal `team=cart` | `team=cart` | lost, `team=platform` | lost, `team=platform` |
| signal `environment=canary` | `environment=canary` | lost, `environment=test` | lost, `environment=test` |

- **`service` and `service.name` disagree** in every signal. `service` never reads the scope, but the scope's `service.name` is still stored as a plain attribute or tag.
- Metrics: known resource names are kept, often renamed (`service`, `env`, `pod_name`). Scope and signal tags are both sent, so the metric has `service.name`, `team` and `environment` twice each.
- `environment` is not a name Datadog knows, so it does not become `env`.

## Honeycomb

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | not found in source | lost, `service.name=cart-worker` | lost, `service.name=cart-worker` |
| resource `team=payments` | not found in source | lost, `team=cart` | lost, `team=cart` |
| resource `environment=prod` | not found in source | lost, `environment=canary` | lost, `environment=canary` |
| scope `service.name=cart-lib` | not found in source | lost, `service.name=cart-worker` | lost, `service.name=cart-worker` |
| scope `team=platform` | not found in source | lost, `team=cart` | lost, `team=cart` |
| scope `environment=test` | not found in source | lost, `environment=canary` | lost, `environment=canary` |
| signal `service.name=cart-worker` | not found in source | `service.name=cart-worker` | `service.name=cart-worker` |
| signal `team=cart` | not found in source | `team=cart` | `team=cart` |
| signal `environment=canary` | not found in source | `environment=canary` | `environment=canary` |

- Metrics: no code for them was found in its library.

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | - | `dataset=checkout` | `dataset=checkout` |

> **Not a field:** the dataset is the place the events are stored in.

## Splunk

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | lost, `service.name=cart-worker` | lost, `service.name=cart-worker` | `service.name=checkout` |
| resource `team=payments` | lost, `team=cart` | lost, `team=cart` | `team=payments` |
| resource `environment=prod` | lost, `environment=canary` | lost, `environment=canary` | `environment=prod` |
| scope `service.name=cart-lib` | lost, `service.name=cart-worker` | lost, `service.name=cart-worker` | lost |
| scope `team=platform` | lost, `team=cart` | lost, `team=cart` | lost |
| scope `environment=test` | lost, `environment=canary` | lost, `environment=canary` | lost |
| signal `service.name=cart-worker` | `service.name=cart-worker` | `service.name=cart-worker` | `attributes.service.name=cart-worker` |
| signal `team=cart` | `team=cart` | `team=cart` | `attributes.team=cart` |
| signal `environment=canary` | `environment=canary` | `environment=canary` | `attributes.environment=canary` |

- This is the Splunk platform through the Collector's `splunk_hec` exporter. It shows what is sent, because Splunk is closed source.
- The scope is never sent. If only the scope sets a key, it is lost with nothing in its place.
- Splunk Observability Cloud is a separate product, see [Splunk/README.md](Splunk/README.md#splunk-observability-cloud).
