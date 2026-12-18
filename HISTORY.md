# OTLP comparison: history and handoff

Last updated: 2026-12-17. Summary of the work so far, so it can continue on another machine. It starts from the point where most repos were already cloned; anything discussed before that is not recorded here.

**For Claude:** read this file first. Findings marked *(source)* were read in the code at the commits below. Those marked *(docs)* came from vendor docs, and *(general)* is general knowledge that was not checked. Nothing has been tested by running it.

## Goal

Compare how projects and vendors convert OTLP data, mainly names. The key question: **can signals be correlated across projects/vendors, ideally by the exact same attribute name?** This matters when a user migrates to another backend, or joins one tool's data with signals stored elsewhere.

For each field, check:

1. Does it survive?
2. What is its exact name?
3. Is the value the same (e.g. hex or base64 trace IDs)?

Suggested first fields: `trace_id`, `span_id`, `service.name`, `k8s.pod.name`, `deployment.environment.name`.

## Status

- [x] Repos cloned and grouped by brand
- [x] Fluent Bit investigated and scoped
- [x] Prometheus source reading: see `Prometheus/README.md`
- [x] Default mapping and attribute conflicts for all projects: see `SUMMARY.md`. Stored values for one input, per vendor: `COMPARISON.md`
- [x] Worked example (one shared input, output per signal) in every `<Brand>/README.md`. Read from source, not tested. **Waiting for review**; after approval, summarise into the root `README.md`
- [ ] **Next: full comparison table across all projects, with a source reference per cell** (proposed, not started)
- [ ] Later: design the bench, then add Docker Compose files under `deployment/` so anyone can reproduce it
- [ ] Open: clone core `open-telemetry/opentelemetry-collector` into `OpenTelemetry/`? It holds the standard `otlpreceiver`, which Tempo, Jaeger, SigNoz, Datadog Agent and ClickStack use. Offered, not answered.

## Decisions

- One folder per brand, with official casing. Repo folders keep their GitHub names.
- If a brand's code lives in the OTel Collector repo, use a virtual folder: `<Brand>/otel-collector/` with symlinks into `OpenTelemetry/`.
- Prometheus and OpenTelemetry are brands with their own folders. Prometheus being metrics-only is fine.
- "main" and "master" both mean the repo's default branch.
- Fluent Bit: **logs only**, represented by **Fluent Bit -> Elasticsearch**. Claude picked Elasticsearch when asked to choose the most popular storage. Checked 2026-12-17 with a rough GitHub code search for public configs: `es` 1090, `cloudwatch_logs` 442, `loki` 439, `forward` 432, `opensearch` 148.
- Fluent Bit's OTLP output is not compared (2026-12-17): it passes everything through, so the backend decides the format. An output to a specific storage is compared.
- Fluentd is left out: no storage backend, and its OTLP input does not rename attributes.
- Splunk added 2026-12-17 at the user's request: the Splunk platform through `splunk_hec`, because that one exporter covers all three signals. Splunk Observability Cloud is only noted (metrics).
- ClickHouse server and HyperDX are not cloned: the conversion is in `clickhouseexporter`.

- 2026-12-18: the example input sets `service.name` (well-known), `team` and `environment` (custom) on all three levels. Every value names its level: `prod` = resource, `staging` = scope, `test` = record, e.g. `service.name=app(test)`, `team=ops(prod)`. `deployment.environment.name` (resource and record only) and `service.version` follow the same rule. Short names keep the focus on the level in brackets.
- 2026-12-18: `COMPARISON.md` holds only the example input, how to read the tables, and one table per vendor. The overview, findings and per-project rules moved to `SUMMARY.md`.
- Source-reading phase: read code only, do not build or run anything. Verify later in the bench.
- Two questions for every project: the default OTLP mapping without extra flags, and what happens when resource, scope and record attributes conflict.
- Per-brand findings go in `<Brand>/README.md`, with links to the source.

## Findings

### Honeycomb
- Husky is a Go library, not a collector and not AI-specific. It translates OTLP traces, logs and profiles into Honeycomb events. No full metrics translator was found. *(source)* Honeycomb metrics are **to be confirmed** by sending the example input to Honeycomb's cloud and reading what is stored (decided 2026-12-18).
- Refinery is the open-source tail-sampling proxy. It accepts OTLP traces and logs and calls Husky to translate. It has no OTLP metrics handler. *(source)*
- Start at `route/otlp_trace.go` (Refinery) and `otlp/traces_direct.go` (Husky).
- Honeycomb accepts OTLP directly, and its docs use the standard OTel Collector. *(docs)* The backend is closed source.

### ClickHouse
- OTLP path: Collector `otlpreceiver` -> `clickhouseexporter` -> SQL inserts. Traces and logs are beta, metrics alpha, profiles in development. *(source)*
- No OTLP receiver was found in the ClickHouse server source (checked at `d31e90a`). *(source)*
- ClickStack/HyperDX ships a custom Collector build with the same exporter (checked at `bea72ba`). *(source)*
- SigNoz has its own ClickHouse exporters, so it is a second design on the same database. *(source)*

### Loki, native OTLP endpoint *(source)*
- Attribute names go through `otlptranslator.LabelNamer`, so `service.name` becomes `service_name`.
- Trace/span IDs are hex strings in structured metadata. Severity is `severity_text` / `severity_number`.
- See `pkg/loghttp/push/otlplabels/labels.go` and `config.go`.

### Elasticsearch, OTel mappings *(source)*
- Dots are kept: `attributes.*`, `resource.attributes.*`, `scope.attributes.*`.
- `trace_id` and `span_id`, with aliases `trace.id` and `span.id`. Passthrough mapping also exposes `service.name` directly.
- See `x-pack/plugin/otel-data/src/main/resources/component-templates/`.

### Fluent Bit *(source)*
- No storage backend of its own.
- OTLP log input keeps `trace_id`, `span_id`, severity and attributes in metadata under `otlp`; resource and scope go in a group header (`src/opentelemetry/flb_opentelemetry_logs.c`).
- **The `es`, `opensearch` and `loki` outputs only read the log body, so those fields are not sent by default.**
- The `opentelemetry` output reads and forwards the metadata.
- The `es` output accepts logs only; `opensearch` accepts logs and traces.

OTLP in, default config, `es` output:

| OTLP log field | In Elasticsearch |
|---|---|
| Timestamp | `@timestamp` |
| Body, plain text | `log` |
| Body, structured | its fields at top level, names unchanged |
| `trace_id`, `span_id` | not sent |
| Severity | not sent |
| Log and resource attributes (e.g. `service.name`) | not sent |

- Default index is `fluent-bit`, which Elasticsearch's OTel index templates should not match.
- Optional `replace_dots` (default off) changes dots to `_`.
- Prometheus text output replaces invalid characters with `_`. Loki output does this for label keys.
- Footnote for the table: many users tail files instead. Names then come from the app's JSON and filters, e.g. `kubernetes.pod_name` instead of `k8s.pod.name`. *(general)*

### Fluentd *(source)*
- `fluent-plugin-opentelemetry` is a separate plugin (checked at `a4332ae`). It puts the whole OTLP request in a `message` field as one JSON string, with a `type` field.

### De facto standards in CNCF *(general)*
- Metrics: Prometheus. Traces: OpenTelemetry for instrumentation and protocol, Jaeger as backend.
- Logs: Fluentd/Fluent Bit for collection; **no CNCF standard backend**. Loki, Tempo and Mimir are Grafana Labs projects, not CNCF.
- Separate databases per signal is the more common setup, which makes matching names more important.

## Repos

| Path | Branch | Commit | Commit date |
|---|---|---|---|
| `Datadog/datadog-agent` | `main` | `0c641fd4f517` | 2026-12-17 |
| `Elastic/elasticsearch` | `main` | `0dd8e85ee1a5` | 2026-12-17 |
| `Fluent/fluent-bit` | `master` | `e7117a6d3b8d` | 2026-12-16 |
| `Grafana/loki` | `main` | `f9114a7f8121` | 2026-12-16 |
| `Grafana/mimir` | `main` | `bec8ca698681` | 2026-12-16 |
| `Grafana/tempo` | `main` | `589840196ef0` | 2026-12-16 |
| `Honeycomb/husky` | `main` | `d378587f3ce2` | 2026-12-11 |
| `Honeycomb/refinery` | `main` | `b71421f41ea1` | 2026-12-11 |
| `Jaeger/jaeger` | `main` | `b5f81b7244bc` | 2026-12-16 |
| `OpenSearch/OpenSearch` | `main` | `94cf73cea8a1` | 2026-12-16 |
| `OpenTelemetry/opentelemetry-collector-contrib` | `main` | `1aeb44ed34af` | 2026-12-16 |
| `Prometheus/prometheus` | `main` | `4c7f3f7a5141` | 2026-12-16 |
| `SigNoz/signoz-otel-collector` | `main` | `5e54ed67d9b9` | 2026-12-17 |

## Rebuild on another PC

Clone this repo, then run `scripts/clone-repos.sh`. It checks out the commits above (`--latest` uses the default branches). The symlinks are committed, so they work once the clones are in place.

`grep -r` and `rg` skip these symlinks when searching from a parent folder; use `grep -R` or `rg -L`. `rg` run from the repo root also skips the cloned projects, because they are in `.gitignore`; add `--no-ignore-vcs`.
