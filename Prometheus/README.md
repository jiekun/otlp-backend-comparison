# Prometheus: how OTLP becomes metrics

Read from source at commit `4c7f3f7a5` (3.17.0-rc.0) and `prometheus/otlptranslator` v1.0.0. Not tested by running it. Metrics only; Prometheus has no OTLP logs or traces endpoint.

## Short answer

**Everything becomes labels, but not all on the same series.** With the default config:

| OTLP | In Prometheus |
|---|---|
| Metric name | `__name__`, dots to `_`, plus unit and type suffixes |
| Data point attributes | Labels on the series, dots to `_` |
| `service.name` (+ `service.namespace`) | Label `job`, as `<namespace>/<name>` or just `<name>` |
| `service.instance.id` | Label `instance` |
| Other resource attributes | **Not on the series.** Labels on a separate `target_info` metric |
| Scope name, version, attributes | **Dropped** unless enabled |
| Exemplar trace/span ID | Exemplar labels `trace_id` / `span_id`, lowercase hex. Not series labels |
| Description, unit, type | Metric metadata, not labels |

## Example (default config)

Input:

```text
resource:   service.name=checkout, service.namespace=shop, service.instance.id=i-1,
            k8s.pod.name=pod-1, deployment.environment.name=prod
metric:     http.server.request.duration, unit "s", histogram
data point: http.request.method=GET
```

Expected output:

```text
http_server_request_duration_seconds_bucket{job="shop/checkout", instance="i-1", http_request_method="GET", le="0.1"}
http_server_request_duration_seconds_count{job="shop/checkout", instance="i-1", http_request_method="GET"}
http_server_request_duration_seconds_sum{job="shop/checkout", instance="i-1", http_request_method="GET"}
target_info{job="shop/checkout", instance="i-1", k8s_pod_name="pod-1", deployment_environment_name="prod"} 1
```

## Correlation impact

| OTel attribute | Where to find it by default | Same name as OTel? |
|---|---|---|
| `service.name` | inside `job`, joined with the namespace if there is one | **No**, name and possibly value differ |
| `service.namespace` | prefix of `job` | **No** |
| `service.instance.id` | `instance` | **No**, value unchanged |
| `k8s.pod.name` | `k8s_pod_name` on `target_info` | **No**, and needs a join |
| `deployment.environment.name` | `deployment_environment_name` on `target_info` | **No**, and needs a join |
| `trace_id`, `span_id` | exemplars only | Yes, but see [exemplars](#8-exemplars) |

To use a resource attribute in a query, join on `job` and `instance`:

```promql
rate(http_server_request_duration_seconds_count[5m])
  * on (job, instance) group_left (k8s_pod_name) target_info
```

Pitfalls:

- **`target_info` is not always written.** It needs `service.name` or `service.instance.id`. If a resource has neither, its other attributes are lost. [helper.go:696-706](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L696-L706)
- **`target_info` leaves out `service.name` itself**, unless `keep_identifying_resource_attributes` is on. [helper.go:650-676](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L650-L676)
- **`service.name` without `service.instance.id`:** several instances share one `job` and have no `instance`, so the join can match several `target_info` series and fail.

## Attribute conflicts

Default config, key `env.id` set to `R` on the resource, `S` on the scope and `A` on the data point:

```text
my_metric{env_id="A", job="...", instance="..."}
target_info{env_id="R", job="...", instance="..."} 1
```

`S` is lost. Nothing is overwritten, because the values are on different series.

| Case | Result |
|---|---|
| Resource vs data point, default | Both kept, on different series |
| Resource vs data point, promoted | Data point wins |
| Data point has `job` or `instance` | Overwritten by the value from the resource |
| Scope, default | Dropped |
| Scope, promoted | Own names with `otel_scope_` prefix |
| `a.b` and `a_b` on the same level | Merged: `a_b="one;two"` |

Comparison with the other projects: [SUMMARY.md](../SUMMARY.md) and [COMPARISON.md](../COMPARISON.md).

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

### Metrics

```text
http_server_requests_total{
  job="app(prod)", instance="app-1",
  service_name="app(test)", deployment_environment_name="test", environment="test", team="ops(test)",
  http_request_method="POST"
} 42

target_info{
  job="app(prod)", instance="app-1",
  deployment_environment_name="prod", environment="prod", service_version="1.0(prod)", team="ops(prod)"
} 1
```

| Key | On the metric | On `target_info` | Lost |
|---|---|---|---|
| `service.name` | `service_name="app(test)"` | `job="app(prod)"` (on both) | scope `app(staging)` |
| `deployment.environment.name` | `test` | `prod` | - |
| `environment` | `test` | `prod` | scope `staging` |
| `service.version` | - | `1.0(prod)` | scope `1.0(staging)` |
| `team` | `ops(test)` | `ops(prod)` | scope `ops(staging)` |

- The service has two names on one series: `job` from the resource and `service_name` from the data point.
- **Joining can change the value.** `... * on (job, instance) group_left (team) target_info` replaces `team="ops(test)"` with `team="ops(prod)"`.
- The scope name, version and attributes are all dropped.
- Unit `{request}` adds nothing to the name. The counter adds `_total`.

Source: [helper.go:144-202](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L144-L202)

## Details and source

### 1. Entry point

- Endpoint: `POST /api/v1/otlp/v1/metrics`. [api.go:539](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/web/api/v1/api.go#L539)
- Off by default; enable with `--web.enable-otlp-receiver`. [main.go:523](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/cmd/prometheus/main.go#L523)
- Handler: protobuf or JSON, then `ConsumeMetrics` maps config to translator settings. [write_otlp_handler.go:180-213](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/write_otlp_handler.go#L180-L213), [write_otlp_handler.go:130-167](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/write_otlp_handler.go#L130-L167)
- Main conversion loop: `FromMetrics`. [metrics_to_prw.go:250-434](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/metrics_to_prw.go#L250-L434)

### 2. Metric names

- Characters outside `[a-zA-Z0-9:]` split the name into tokens, joined by a single `_`. [metric_namer.go:225-265](https://github.com/prometheus/otlptranslator/blob/v1.0.0/metric_namer.go#L225-L265)
- Unit is added as a full word: `s` to `_seconds`, `By` to `_bytes`, `ms` to `_milliseconds`. Values are not converted. [metric_namer.go:34](https://github.com/prometheus/otlptranslator/blob/v1.0.0/metric_namer.go#L34)
- Units in braces such as `{request}` are ignored; `By/s` style units become `_bytes_per_second`. [unit_namer.go:94-116](https://github.com/prometheus/otlptranslator/blob/v1.0.0/unit_namer.go#L94-L116)
- Monotonic sums get `_total`. Gauges with unit `1` get `_ratio`. [metric_namer.go:237-249](https://github.com/prometheus/otlptranslator/blob/v1.0.0/metric_namer.go#L237-L249)
- A suffix already in the name is not repeated.
- A leading digit gets a `_` prefix. [metric_namer.go:259-262](https://github.com/prometheus/otlptranslator/blob/v1.0.0/metric_namer.go#L259-L262)

### 3. Label names

- Characters outside `[a-zA-Z0-9]` become `_`. By default repeated underscores are kept. [strconv.go:30-45](https://github.com/prometheus/otlptranslator/blob/v1.0.0/strconv.go#L30-L45)
- Leading digit: `1st` becomes `key_1st`. Single leading underscore: `_private` becomes `key_private`. [label_namer.go:65-91](https://github.com/prometheus/otlptranslator/blob/v1.0.0/label_namer.go#L65-L91)
- **Collisions are merged, not rejected:** `a.b="one"` and `a_b="two"` become `a_b="one;two"`, with a warning. [helper.go:238-244](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L238-L244)
- Values are always strings. Arrays and maps use their JSON text form. [helper.go:94-99](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L94-L99)
- A label with an empty value is dropped. [helper.go:258-260](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L258-L260)

### 4. Which value wins

Labels are applied in this order ([helper.go:144-216](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L144-L216)):

1. Data point attributes.
2. Promoted resource attributes, only if the label is not set yet, so **the data point wins**.
3. `job` and `instance` from the resource, which **overwrite** data point attributes with those names.
4. Scope labels, then type and unit labels, if enabled.
5. `__name__`.

### 5. Resource attributes

- `job` and `instance` are built in `setResourceContext`. [metrics_to_prw.go:507-517](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/metrics_to_prw.go#L507-L517)
- Promotion copies chosen resource attributes onto every series. Nothing is promoted by default. [metrics_to_prw.go:455-488](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/metrics_to_prw.go#L455-L488)
- `target_info` is a gauge with value `1`, written from the earliest to the latest timestamp in the batch, at intervals of half the lookback delta (5m by default). [helper.go:641-753](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L641-L753)

### 6. Scope

- Ignored by default. With `promote_scope_metadata: true`, adds `otel_scope_name`, `otel_scope_version`, `otel_scope_schema_url` and `otel_scope_<attribute>`. [metrics_to_prw.go:533-562](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/metrics_to_prw.go#L533-L562), [helper.go:175-183](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L175-L183)
- Skipped if the scope name is empty.

### 7. Metric types

| OTLP type | Result | Source |
|---|---|---|
| Gauge | one series | [number_data_points.go:32-74](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/number_data_points.go#L32-L74) |
| Sum, monotonic | one series, counter | [number_data_points.go:76-126](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/number_data_points.go#L76-L126) |
| Sum, non-monotonic | one series, gauge | [otlp_to_openmetrics_metadata.go:28-38](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/otlp_to_openmetrics_metadata.go#L28-L38) |
| Histogram | classic `_bucket` (with `le`), `_sum`, `_count` | [helper.go:320-435](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L320-L435) |
| Histogram, with `convert_histograms_to_nhcb` | one native histogram with custom buckets | [histograms.go:265-324](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/histograms.go#L265-L324) |
| Exponential histogram | one native histogram | [histograms.go:42-101](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/histograms.go#L42-L101) |
| Summary | `quantile` series, `_sum`, `_count` | [helper.go:560-615](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L560-L615) |

- **Delta temporality is dropped by default.** The request can still return 200; only a warning is logged. [metrics_to_prw.go:307-318](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/metrics_to_prw.go#L307-L318)
- Use `--enable-feature=otlp-native-delta-ingestion` to store raw deltas. `otlp-deltatocumulative` converts them, but is deprecated. [main.go:339-348](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/cmd/prometheus/main.go#L339-L348)
- Timestamps go from nanoseconds to milliseconds. [helper.go:755-758](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L755-L758)

### 8. Exemplars

- Trace and span IDs become hex `trace_id` / `span_id` exemplar labels. [helper.go:465-477](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L465-L477)
- Exemplar attribute names are **not** sanitised, so `user.id` keeps its dot. [helper.go:490-498](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L490-L498)
- Those attributes are dropped if the exemplar labels would exceed 128 characters in total. [helper.go:56](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/helper.go#L56)
- Exemplars on gauges are not read ([number_data_points.go:32-74](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/storage/remote/otlptranslator/prometheusremotewrite/number_data_points.go#L32-L74)).
- Storing exemplars needs `--enable-feature=exemplar-storage`. [main.go:246](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/cmd/prometheus/main.go#L246)
- A `trace_id` sent as a normal data point attribute is different: it becomes a series label.

## Config that changes naming

Under `otlp:` in `prometheus.yml`. [config.go:1853-1871](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/config/config.go#L1853-L1871), defaults [config.go:281-287](https://github.com/prometheus/prometheus/blob/4c7f3f7a5141e879144af2e08935410c06e6308a/config/config.go#L281-L287)

| Option | Default | Effect |
|---|---|---|
| `translation_strategy` | `UnderscoreEscapingWithSuffixes` | See below |
| `promote_resource_attributes` | none | Copy listed attributes onto every series |
| `promote_all_resource_attributes` | `false` | Copy all, except `ignore_resource_attributes` |
| `keep_identifying_resource_attributes` | `false` | Also keep `service.*` on `target_info` |
| `promote_scope_metadata` | `false` | Add `otel_scope_*` labels |
| `convert_histograms_to_nhcb` | `false` | Native histograms instead of `_bucket` series |
| `label_name_underscore_sanitization` | `true` | `_x` becomes `key_x` |
| `label_name_preserve_multiple_underscores` | `true` | Keep repeated `_` |

Translation strategies ([strategy.go:25-60](https://github.com/prometheus/otlptranslator/blob/v1.0.0/strategy.go#L25-L60)), for counter `http.requests` with unit `By`:

| Strategy | Metric name | Label `k8s.pod.name` |
|---|---|---|
| `UnderscoreEscapingWithSuffixes` | `http_requests_bytes_total` | `k8s_pod_name` |
| `UnderscoreEscapingWithoutSuffixes` | `http_requests` | `k8s_pod_name` |
| `NoUTF8EscapingWithSuffixes` | `http.requests_bytes_total` | `k8s.pod.name` |
| `NoTranslation` (marked experimental) | `http.requests` | `k8s.pod.name` |

**Closest to OTel names:**

```yaml
otlp:
  translation_strategy: NoTranslation
  promote_resource_attributes:
    - service.name
    - service.namespace
    - k8s.pod.name
    - deployment.environment.name
```

Promoting `service.name` adds it next to `job`, which is still written. Dotted names need quotes in PromQL: `{"http.requests", "k8s.pod.name"="pod-1"}`.

## To verify in the bench

- The example output above, and the `target_info` join.
- Delta metrics: confirm the 200 response with dropped data.
- Attribute collisions producing `one;two`.
