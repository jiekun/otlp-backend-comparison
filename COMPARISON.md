# Default OTLP mapping and attribute conflicts

For every project, two questions:

1. **Default:** with no extra flags, how does OTLP become the native format?
2. **Conflict:** what happens when the same key is set on the resource, the scope and the record (data point, span or log record)?

Read from source at the commits in `repos.txt`. Not tested by running it. "Default" means default naming and mapping options; where OTLP ingestion itself must be switched on, the section says so.

Example used below: key `env.id` is `R` on the resource, `S` on the scope and `A` on the record.

## Summary

| Project | Signals | Dots in names | Levels kept apart? | Same key at several levels: which value? |
|---|---|---|---|---|
| Prometheus | metrics | `_` | Resource in `target_info`; scope dropped | No conflict: series has `A`, `target_info` has `R`, `S` is lost |
| Mimir | metrics | `_` | Same as Prometheus | Same as Prometheus |
| Loki | logs | `_` | **No**, merged per log line | Depends on the key, see [Loki](#loki) |
| Tempo | traces | kept | Yes | All kept. Unscoped query reads `A`, then `R`, then `S` |
| Jaeger (memory, default) | traces | kept | Yes | All kept. Search matches `A` **or** `R` |
| Jaeger (Elasticsearch) | traces | kept in tag keys | Span and resource only | `A` and `R` kept; **`S` lost** |
| Elasticsearch | logs, metrics, traces | kept | Yes | All kept. Short name reads **`R`** |
| OpenSearch (exporter) | logs, traces, metrics | kept | Yes | All kept; full path needed |
| ClickHouse (exporter) | all | kept | Yes | All kept in separate columns |
| SigNoz logs, traces | logs, traces | kept | Yes | All kept in separate columns |
| SigNoz metrics | metrics | kept | Kept, plus one merged `labels` | `labels` has **`R`** |
| Datadog traces | traces | kept, some renamed | **No**, merged | **`S`** |
| Datadog logs | logs | kept, some renamed | **No**, merged | **`S`** |
| Datadog metrics | metrics | kept, some renamed | **No**, one tag list | `A` and `S` both sent as duplicate tags; `R` only for known keys |
| Honeycomb | logs, traces | kept | **No**, merged | `A` |
| Splunk logs, metrics | logs, metrics | kept | **No**, merged; scope dropped | `A` |
| Splunk traces | traces | kept | Span and resource only | `A` and `R` kept; **`S` lost** |
| Fluent Bit to Elasticsearch | logs | n/a | Only the body and time are stored | None of the three is stored |

## Key names and values

### Example input

Every table below uses this input. It is simplified OTLP, cut down to the attributes that matter here. `signal` stands for the log record, the metric data point or the span; all three carry the same attributes.

```json
{
  "resource": {
    "attributes": {
      "service.name": "checkout",
      "team": "payments"
    }
  },
  "scope": {
    "attributes": {
      "team": "platform"
    }
  },
  "signal": {
    "attributes": {
      "service.name": "cart-worker",
      "team": "cart"
    }
  }
}
```

Two keys are set more than once, each time with a different value:

| Key | Resource | Scope | Signal | What it tests |
|---|---|---|---|---|
| `service.name` | `checkout` | - | `cart-worker` | a well-known key that many backends treat specially |
| `team` | `payments` | `platform` | `cart` | any custom key, set on all three levels |

The values differ on purpose, so the value you see tells you which level it came from. The full input, with more attributes, is in each project's README, for example [ClickHouse](ClickHouse/README.md#input).

### How to read the tables

There is one small table per project. The first column is the input from above. The other columns show how it is stored with default settings, as `key=value`.

- **lost** means the value is not stored as an attribute. If another value took its place, that one is shown after it.
- **Also available as** lists extra names for a value that is already in the main table. `-` means there is none.
- `x['y']` means key `y` inside `x`, whatever the real storage or query syntax is.

### CNCF graduated projects

| Input | Prometheus (metrics) | Fluent Bit to Elasticsearch (logs) | Jaeger with Elasticsearch (traces) |
|---|---|---|---|
| resource `service.name=checkout` | `job=checkout` | lost | `process.serviceName=checkout` |
| resource `team=payments` | `team=payments` on `target_info` | lost | `process.tags['team']=payments` |
| scope `team=platform` | lost | lost | lost |
| signal `service.name=cart-worker` | `service_name=cart-worker` | lost | `tags['service.name']=cart-worker` |
| signal `team=cart` | `team=cart` | lost | `tags['team']=cart` |

- Fluent Bit: it has no storage, so it is shown with its Elasticsearch output (`es`). Only the log body and time are stored. Its OTLP output passes everything through and is not compared, see [Fluent/README.md](Fluent/README.md).
- Fluent Bit with extra settings: a short Lua filter can keep all values, each level under its own name (`resource.attributes.team`, `scope.attributes.team`, `attributes.team`). It does not need to know which fields conflict. See [the script](Fluent/README.md#with-extra-settings-keep-every-level).
- Prometheus: dots in names become `_`.
- Jaeger: shown with Elasticsearch storage. The default in-memory storage and ClickHouse keep the scope value too, see [Jaeger](#jaeger).

### Grafana: stored values

| Input | Mimir (metrics) | Loki (logs) | Tempo (traces) |
|---|---|---|---|
| resource `service.name=checkout` | `job=checkout` | `service_name=checkout` | `resource.service.name=checkout` |
| resource `team=payments` | `team=payments` on `target_info` | one value only, see [Loki](#loki) | `resource.team=payments` |
| scope `team=platform` | lost | one value only, see [Loki](#loki) | `instrumentation.team=platform` |
| signal `service.name=cart-worker` | `service_name=cart-worker` | `service_name_extracted=cart-worker` | `span.service.name=cart-worker` |
| signal `team=cart` | `team=cart` | one value only, see [Loki](#loki) | `span.team=cart` |

- Mimir and Loki: dots in names become `_`.

### Elasticsearch: stored values

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `resource.attributes.service.name=checkout` | `resource.attributes.service.name=checkout` | `resource.attributes.service.name=checkout` |
| resource `team=payments` | `resource.attributes.team=payments` | `resource.attributes.team=payments` | `resource.attributes.team=payments` |
| scope `team=platform` | `scope.attributes.team=platform` | `scope.attributes.team=platform` | `scope.attributes.team=platform` |
| signal `service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` |
| signal `team=cart` | `attributes.team=cart` | `attributes.team=cart` | `attributes.team=cart` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `service.name=checkout` | `service.name=checkout` | `service.name=checkout` |
| resource `team=payments` | `team=payments` | `team=payments` | `team=payments` |

The short name reads the resource value, even when the scope or the signal sets the same key.

### OpenSearch: stored values

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `resource.service.name=checkout` | `resource.service.name=checkout` | `resource.service.name=checkout` |
| resource `team=payments` | `resource.team=payments` | `resource.team=payments` | `resource.team=payments` |
| scope `team=platform` | `instrumentationScope.attributes.team=platform` | `instrumentationScope.attributes.team=platform` | `instrumentationScope.attributes.team=platform` |
| signal `service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` | `attributes.service.name=cart-worker` |
| signal `team=cart` | `attributes.team=cart` | `attributes.team=cart` | `attributes.team=cart` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `serviceName=checkout` | - | - |

### ClickHouse: stored values

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `ResourceAttributes['service.name']=checkout` | `ResourceAttributes['service.name']=checkout` | `ResourceAttributes['service.name']=checkout` |
| resource `team=payments` | `ResourceAttributes['team']=payments` | `ResourceAttributes['team']=payments` | `ResourceAttributes['team']=payments` |
| scope `team=platform` | `ScopeAttributes['team']=platform` | `ScopeAttributes['team']=platform` | `ScopeAttributes['team']=platform` |
| signal `service.name=cart-worker` | `Attributes['service.name']=cart-worker` | `LogAttributes['service.name']=cart-worker` | `SpanAttributes['service.name']=cart-worker` |
| signal `team=cart` | `Attributes['team']=cart` | `LogAttributes['team']=cart` | `SpanAttributes['team']=cart` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `ServiceName=checkout` | `ServiceName=checkout` | `ServiceName=checkout` |

### SigNoz: stored values

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `resource_attrs['service.name']=checkout` | `resources_string['service.name']=checkout` | `resources_string['service.name']=checkout` |
| resource `team=payments` | `resource_attrs['team']=payments` | `resources_string['team']=payments` | `resources_string['team']=payments` |
| scope `team=platform` | `scope_attrs['team']=platform` | `scope_string['team']=platform` | `scope.attributes.team=platform` |
| signal `service.name=cart-worker` | `attrs['service.name']=cart-worker` | `attributes_string['service.name']=cart-worker` | `attributes_string['service.name']=cart-worker` |
| signal `team=cart` | `attrs['team']=cart` | `attributes_string['team']=cart` | `attributes_string['team']=cart` |

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `labels['service.name']=checkout` | - | - |
| resource `team=payments` | `labels['team']=payments` | - | - |

### Datadog: stored values

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | `service=checkout` | `service=checkout` | lost, `service=cart-worker` |
| resource `team=payments` | lost, not a known name | lost, `team=platform` | lost, `team=platform` |
| scope `team=platform` | `team=platform` | `team=platform` | `team=platform` |
| signal `service.name=cart-worker` | `service.name=cart-worker` | lost, `service.name=checkout` | `service=cart-worker` |
| signal `team=cart` | `team=cart` | lost, `team=platform` | lost, `team=platform` |

- Metrics: known resource names are kept, often renamed (`env`, `pod_name`). Both `team` tags are sent, so the metric has `team` twice.

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | - | `service.name=checkout` | - |

### Honeycomb: stored values

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | not found in source | lost, `service.name=cart-worker` | lost, `service.name=cart-worker` |
| resource `team=payments` | not found in source | lost, `team=cart` | lost, `team=cart` |
| scope `team=platform` | not found in source | lost, `team=cart` | lost, `team=cart` |
| signal `service.name=cart-worker` | not found in source | `service.name=cart-worker` | `service.name=cart-worker` |
| signal `team=cart` | not found in source | `team=cart` | `team=cart` |

- Metrics: no code for them was found in its library.

Also available as:

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | - | `dataset=checkout` | `dataset=checkout` |

The dataset is the place the events are stored in, not a field on the event.

### Splunk: stored values

| Input | Metrics | Logs | Traces |
|---|---|---|---|
| resource `service.name=checkout` | lost, `service.name=cart-worker` | lost, `service.name=cart-worker` | `service.name=checkout` |
| resource `team=payments` | lost, `team=cart` | lost, `team=cart` | `team=payments` |
| scope `team=platform` | lost, `team=cart` | lost, `team=cart` | lost |
| signal `service.name=cart-worker` | `service.name=cart-worker` | `service.name=cart-worker` | `attributes.service.name=cart-worker` |
| signal `team=cart` | `team=cart` | `team=cart` | `attributes.team=cart` |

- This is the Splunk platform through the Collector's `splunk_hec` exporter. It shows what is sent, because Splunk is closed source.
- The scope is never sent. If only the scope sets a key, it is lost with nothing in its place.
- Splunk Observability Cloud is a separate product, see [Splunk/README.md](Splunk/README.md#splunk-observability-cloud).

## Main findings

- **There is no common precedence.** The record wins in Honeycomb and in Splunk logs and metrics, the resource wins in Elasticsearch short names and SigNoz metrics, and the scope wins in Datadog traces and logs.
- **Data is really lost** where levels are merged: Datadog traces and logs, Honeycomb, Splunk logs and metrics, and (for scope) Prometheus, Mimir, Jaeger on Elasticsearch and Splunk.
- **Where all values are kept, the query decides.** Use the scoped form (`resource.x`, `span.x`, `ResourceAttributes['x']`) and not the short name.
- **`service.name` is the risky key.** Setting it on a record as well as the resource gives different answers per project:

| `service.name` = `R` on the resource, `A` on the record | Service shown |
|---|---|
| Prometheus, Mimir | `job="R"`, plus a separate label `service_name="A"` |
| Loki | `service_name="R"`; `A` appears as `service_name_extracted` |
| Tempo | `resource.service.name` is `R`; unscoped `.service.name` is `A` |
| Jaeger | `R` |
| ClickHouse | `ServiceName` is `R` |
| Elasticsearch | short name `service.name` is `R` |
| Datadog traces | `A` |
| Honeycomb | dataset from `R`, but field `service.name` is `A` |
| Splunk logs, metrics | `A` |
| Splunk traces | field `service.name` is `R`; `A` is in the span's `attributes` |

## Per project

### Prometheus

- **Default:** data point attributes become labels. Resource becomes `job`, `instance` and `target_info`. Scope is dropped. The receiver itself is off until `--web.enable-otlp-receiver`. Details: [Prometheus/README.md](Prometheus/README.md).
- **Conflict, resource vs record:** none by default, they are on different series. If the resource attribute is promoted, the data point wins. [helper.go:157-162](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L157-L162)
- **Exception:** a data point attribute named `job` or `instance` is overwritten by the value from the resource. [helper.go:163-169](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L163-L169)
- **Conflict, scope:** ignored by default. If promoted, it gets an `otel_scope_` prefix, so it rarely collides.
- **Same level, after renaming:** `a.b` and `a_b` merge into `a_b="one;two"`. [helper.go:238-244](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L238-L244)

### Mimir

- **Default:** uses Prometheus's own converter, so labels, `target_info` and conflicts follow the same rules. [otel.go:690-700](https://github.com/grafana/mimir/blob/bec8ca6986816c9edef27b800ea6e1dff86366e8/pkg/distributor/otel.go#L690-L700)
- **Difference: no unit or type suffixes by default.** `http.server.request.duration` becomes `http_server_request_duration`, not `..._seconds`. Counters get no `_total`. [limits.go:469](https://github.com/grafana/mimir/blob/bec8ca6986816c9edef27b800ea6e1dff86366e8/pkg/util/validation/limits.go#L469), [limits.go:1863-1888](https://github.com/grafana/mimir/blob/bec8ca6986816c9edef27b800ea6e1dff86366e8/pkg/util/validation/limits.go#L1863-L1888)
- So the same OTLP metric has **different names in Prometheus and Mimir** by default.

### Loki

- **Default:**
  - 18 listed resource attributes (such as `service.name`, `k8s.pod.name`, `deployment.environment.name`) become index labels. [config.go:60-77](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlplabels/config.go#L60-L77)
  - Other resource, all scope and all log attributes become structured metadata on each line, **without a level prefix**. [otlp.go:369-370](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlp.go#L369-L370)
  - Scope name and version become `scope_name` and `scope_version`.
  - Missing `service.name` falls back to another label, then `unknown_service`. [labels.go:143-155](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlplabels/labels.go#L143-L155)
- **Conflict, index label vs log or scope attribute:** the label keeps its name. The other value is shown as `<name>_extracted`. [labels.go:435-447](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L435-L447)
- **Conflict, both in structured metadata** (such as `env.id`): all values are stored, but **a query sees only one**. Each value read overwrites the one before, and filters run after that. [labels.go:413-419](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/labels.go#L413-L419), [pipeline.go:355-368](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logql/log/pipeline.go#L355-L368)
  - Values are added in the order log, resource, scope, then sorted by name only, and the last one wins. [otlp.go:369-370](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/loghttp/push/otlp.go#L369-L370), [symbols.go:219](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/chunkenc/symbols.go#L219)
  - **Up to 12 metadata fields on the line, the scope value wins.** This relies on how Go's sort works today, which Go does not promise to keep.
  - **Above 12, the winner is unpredictable.** The example in the README has 15.
  - Loki documents another order, log over scope over resource. It applies only with `-distributor.otlp.defer-attribute-expansion`, which is off by default. [internal_push.go:89-91](https://github.com/grafana/loki/blob/f9114a7f81215530e5524e3d5e14b781409c8084/pkg/logproto/internal_push.go#L89-L91)

Example: one log line stored with `a=1`, `a=2` and `a=3`, where `a=3` is the last one read:

| Query | Result |
|---|---|
| `{...}` | line returned, showing only `a=3` |
| `{...} \| a="3"` | match |
| `{...} \| a="1"` or `{...} \| a="2"` | **no match, and no error or warning** |
| `{...} \| a=~"1\|2"` | no match |
| `{...} \| a!="3"` | line is left out |
| `sum by (a) (count_over_time({...}[5m]))` | counted once, under `a=3` |

To avoid it: rename the attribute before sending (for example to `scope.a`), or drop the levels you do not need with `action: drop` in `otlp_config`.

- Different OTel names can also collide, because `a.b` and `a_b` both become `a_b`.
- Unlike Prometheus, repeated underscores are collapsed and `_x` is not changed to `key_x`.

### Tempo

- **Default:** names unchanged. Resource, scope and span attributes are stored in separate places. `service.name` has its own resource column. [schema.go:418-460](https://github.com/grafana/tempo/blob/589840196ef086221ad39255671533bf9a085d94/tempodb/encoding/vparquet5/schema.go#L418-L460)
- **Conflict:** nothing is overwritten. `resource.x`, `span.x` and `instrumentation.x` each return their own value.
- Unscoped `.x` uses the first match: span, resource, event, link, scope. [block_traceql.go:271-303](https://github.com/grafana/tempo/blob/589840196ef086221ad39255671533bf9a085d94/tempodb/encoding/vparquet5/block_traceql.go#L271-L303)

### Jaeger

- **Default storage is in-memory**, which keeps the OTLP structure. [all-in-one.yaml:39-41](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/cmd/jaeger/internal/all-in-one.yaml#L39-L41)
- **Conflict:** all kept. An unqualified search checks span **and** resource attributes, so either value matches. [filter.go:846-854](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/memory/filter.go#L846-L854)
- **With Elasticsearch:**
  - Span attributes go to `tags`, resource attributes to `process.tags`, and `service.name` to the process service name. [to_dbmodel.go:87-104](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/elasticsearch/tracestore/to_dbmodel.go#L87-L104)
  - Scope name and version become tags. **Scope attributes are dropped.** [to_dbmodel.go:345-364](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/elasticsearch/tracestore/to_dbmodel.go#L345-L364)
- **With ClickHouse:** resource, scope and span attributes are all stored separately. [writer.go:60-66](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/clickhouse/tracestore/writer.go#L60-L66)

### Elasticsearch

This is the native endpoint (`/_otlp/v1/logs`, `/metrics`, `/traces`).

- **Default:** names unchanged, under `resource.attributes`, `scope.attributes` and `attributes`. IDs are hex in `trace_id` and `span_id`. [LogDocumentBuilder.java:43-74](https://github.com/elastic/elasticsearch/blob/0dd8e85ee1a567ed99703f01daaa7210db690047/x-pack/plugin/otel-data/src/main/java/org/elasticsearch/xpack/oteldata/otlp/docbuilder/LogDocumentBuilder.java#L43-L74)
- **Conflict:** all kept under their full paths.
- The short name is resolved by priority: attributes 20, scope 30, resource 40, highest wins. So **`env.id` reads the resource value.** [otel@mappings.yaml:24-62](https://github.com/elastic/elasticsearch/blob/0dd8e85ee1a567ed99703f01daaa7210db690047/x-pack/plugin/otel-data/src/main/resources/component-templates/otel%40mappings.yaml#L24-L62), rule in [passthrough.md:90-122](https://github.com/elastic/elasticsearch/blob/0dd8e85ee1a567ed99703f01daaa7210db690047/docs/reference/elasticsearch/mapping-reference/passthrough.md#L90-L122)

### OpenSearch

No OTLP ingestion was found in OpenSearch itself. This is the `opensearchexporter` in the OTel Collector, default mode `ss4o`.

- **Default:** record attributes in `attributes`, scope in `instrumentationScope.attributes`, resource in `resource`. [encoder.go:125-169](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/opensearchexporter/encoder.go#L125-L169)
- Resource values are turned into strings; the other levels keep their types.
- IDs are named **`traceId` / `spanId`**, not `trace_id` as in Elasticsearch and Loki.
- **Conflict:** all kept. No short name is set up by the exporter.

### ClickHouse

- **Default:** `ResourceAttributes`, `ScopeAttributes` and `SpanAttributes` / `LogAttributes` / `Attributes` (metrics) are separate map columns. Names unchanged, values turned into strings. [exporter_traces.go:118-178](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/clickhouseexporter/exporter_traces.go#L118-L178)
- `ServiceName` comes from the resource only. [util.go:16-22](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/exporter/clickhouseexporter/internal/util.go#L16-L22)
- IDs are in `TraceId` and `SpanId`, as hex.
- **Conflict:** none, all kept.

### SigNoz

- **Logs, default:** `resources_string`, `scope_string`, and `attributes_string` / `_number` / `_bool` by type. **Conflict:** all kept. [exporter.go:625-636](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/clickhouselogsexporter/exporter.go#L625-L636)
- **Traces, default:** the same idea, with scope in its own column. **Conflict:** all kept. [clickhouse_exporter_v3.go:223-287](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/clickhousetracesexporter/clickhouse_exporter_v3.go#L223-L287)
- **Metrics, default:** `attrs`, `scope_attrs` and `resource_attrs` are stored separately, plus a merged `labels` JSON.
- **Metrics conflict:** in `labels` the last map wins, in the order point, scope, resource. So **the resource wins**. [batch.go:115](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/exporter/signozclickhousemetrics/batch.go#L115), [label.go:61-72](https://github.com/SigNoz/signoz-otel-collector/blob/5e54ed67d9b989b520cf89c5c118816292cc2601/internal/common/fingerprint/label.go#L61-L72)
- How SigNoz's query side resolves a name without a level was not checked. It is in a different repo.

### Datadog

This is the Agent. Logs over OTLP are **off** by default; metrics and traces are on once a receiver is configured. [all_settings.go:1788-1811](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/config/setup/generatedsettings/all_settings.go#L1788-L1811)

- **Renaming:** known resource attributes get Datadog names in tags: `service.name` -> `service`, `deployment.environment.name` -> `env`, `k8s.pod.name` -> `pod_name`. [attributes.go:46-95](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/attributes/attributes.go#L46-L95)
- **Traces conflict:** span beats resource, as the code comment says. But scope attributes are written last and **overwrite both**. [transform.go:484-500](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/trace/transform/transform.go#L484-L500), [transform.go:552-566](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/trace/transform/transform.go#L552-L566)
  - If the span value is a number, it is stored separately as a metric, so the scope text value does not replace it.
- **Logs conflict:** log, then resource, then scope, each overwriting the previous. So **the scope wins, then the resource**. [transform.go:92-164](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/logs/transform.go#L92-L164)
- **Metrics:**
  - Resource attributes become tags only if they are in the known list, because `resource_attributes_as_tags` is off.
  - Scope name, version and attributes are added as tags by default. [metadata.go:31-39](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/metrics/internal/instrumentationscope/metadata.go#L31-L39)
  - **Conflict:** tags are joined in one list without removing duplicates here, so `env.id:S` and `env.id:A` can both be sent. [dimensions.go:97-102](https://github.com/DataDog/datadog-agent/blob/0c641fd4f517da9b91db393edae978b138a2d30d/pkg/opentelemetry-mapping-go/otlp/metrics/dimensions.go#L97-L102)
- What Datadog's closed backend does next is unknown.

### Honeycomb

This is Husky, the translation library. Metrics were not found in it.

- **Default:** one flat event. Names unchanged, no level prefix. Scope name and version become `library.name` and `library.version`. [common.go:413-436](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/common.go#L413-L436)
- IDs are named `trace.trace_id`, and `trace.span_id` for spans. For logs the span ID goes to `trace.parent_id`. [logs.go:70-77](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/logs.go#L70-L77)
- **Conflict:** record, then scope, then resource. Only the winner is kept. [logs.go:97-106](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/logs.go#L97-L106), [traces_direct.go:1431-1434](https://github.com/honeycombio/husky/blob/d378587f3ce29edec8b3a8b6a08e934fd73a27b4/otlp/traces_direct.go#L1431-L1434)
- In logs, attributes also overwrite built-in fields, so a log attribute called `severity` replaces the real one.
- The dataset comes from the resource `service.name`, even if the record overrides the field.

### Splunk

This is the Splunk platform through the Collector's `splunk_hec` exporter. More in [Splunk/README.md](Splunk/README.md).

- **Default:** names unchanged, no level prefix. The scope is never sent.
- **Logs and metrics conflict:** resource first, then record on top, so **the record wins**. [logs_to_splunk.go:50-81](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/logs_to_splunk.go#L50-L81), [metrics_to_splunk.go:244-248](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/metrics_to_splunk.go#L244-L248)
- **Traces:** no conflict. Resource attributes go to `fields`, span attributes stay inside the event. [traces_to_splunk.go:50-81](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/traces_to_splunk.go#L50-L81)
- So `service.name` can differ between a trace and its own logs. Link them by `trace_id`.

### Fluent Bit to Elasticsearch

- **Default:** only the log body and time are stored. Resource, scope and log attributes, trace ID, span ID and severity stay in metadata this output does not read. [Fluent/README.md](Fluent/README.md)
- **Conflict:** does not apply.

## To verify in the bench

Send one record per signal with `env.id` and `service.name` set differently at all three levels, then check:

- Loki: which `env_id` value is returned with few fields and with more than 12, and filter on each value.
- Datadog: scope overwriting span and log values.
- Elasticsearch: short name returning the resource value.
- Prometheus vs Mimir: different names for the same metric.
