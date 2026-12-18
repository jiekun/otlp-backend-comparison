# Fluent Bit: what it sends on from OTLP logs

Fluent Bit has no storage of its own, so this shows what it sends on. It covers its OpenTelemetry input with two outputs: OTLP (`opentelemetry`) and Elasticsearch (`es`), logs only.

**In the comparison:** only the Elasticsearch output, because it decides what is stored. The OTLP output passes everything through, so the backend decides.

Use the OTLP output if the backend accepts OTLP: it keeps every attribute. The Elasticsearch output drops them all.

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

### Elasticsearch output

Index `fluent-bit`:

```json
{
  "@timestamp": "2025-10-09T08:53:20.000Z",
  "log": "cart updated"
}
```

### What you see with the Elasticsearch output

| Key | Value kept | Lost |
|---|---|---|
| `service.name` | - | `app(prod)`, `app(staging)`, `app(test)` |
| `deployment.environment.name` | - | `prod`, `test` |
| `environment` | - | `prod`, `staging`, `test` |
| `service.version` | - | `1.0(prod)`, `1.0(staging)` |
| `team` | - | `ops(prod)`, `ops(staging)`, `ops(test)` |
| trace and span ID, severity | - | all |

- **There is no conflict because nothing is kept.** Only the body and the time are sent.
- **These logs cannot be correlated with any other signal by default**, not even by trace ID.
- If the body is a map instead of text, its keys become the document fields.
- Fluent Bit still holds the attributes as metadata. The Elasticsearch output just does not read it.

Source: body [flb_opentelemetry_logs_proto.c:781-815](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/src/opentelemetry/flb_opentelemetry_logs_proto.c#L781-L815), output reads only the body [es.c:923](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_es/es.c#L923), time field [es.c:958-960](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_es/es.c#L958-L960)

### With extra settings: keep every level

Not default. The `es` output has no option for this, but a Lua filter can copy the attributes into the body. A function with 5 arguments also gets the resource and scope (`group`) and the log metadata. **Not tested by running it.**

```lua
local function hex(s)
  return s and (s:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

function keep_levels(tag, ts, group, metadata, record)
  local otlp = metadata.otlp or {}
  return 1, ts, metadata, {
    body          = record,
    resource      = group.resource,
    scope         = group.scope,
    attributes    = otlp.attributes,
    severity_text = otlp.severity_text,
    trace_id      = hex(otlp.trace_id),  -- raw bytes, so convert to hex
    span_id       = hex(otlp.span_id),
  }
end
```

The script copies whole levels and names no attribute, so nobody has to know in advance which fields conflict. For `team` set on all three levels (`service.name` and `environment` work the same way):

| Setup | Stored | Which value wins? |
|---|---|---|
| No script (default) | no `team` | none, all three are lost |
| Script above | `resource.attributes.team=ops(prod)`, `scope.attributes.team=ops(staging)`, `attributes.team=ops(test)` | no conflict, all kept |
| Script that merges all levels into one flat list | one `team` | the level the script copies last; the others are lost without a warning |

Source: 5 arguments [lua.c:246-249](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/filter_lua/lua.c#L246-L249), values passed to the script [lua.c:559-575](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/filter_lua/lua.c#L559-L575), IDs held as raw bytes [flb_opentelemetry_logs_proto.c:421-439](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/src/opentelemetry/flb_opentelemetry_logs_proto.c#L421-L439)

### OTLP output

The request sent on has the same resource, scope and log record as the input above. Nothing is renamed or merged.

| Key | Resource | Scope | Record |
|---|---|---|---|
| `service.name` | `app(prod)` | `app(staging)` | `app(test)` |
| `deployment.environment.name` | `prod` | - | `test` |
| `environment` | `prod` | `staging` | `test` |
| `service.version` | `1.0(prod)` | `1.0(staging)` | - |
| `team` | `ops(prod)` | `ops(staging)` | `ops(test)` |
| trace and span ID, severity | - | - | sent |

- The input keeps resource and scope in a group record and the log attributes in metadata under `otlp`. This output reads both back.
- The text body is held as `log` inside Fluent Bit and is sent as plain text again.
- This holds for default settings without filters. Changing `logs_metadata_key` on the input, or a filter that edits records, can change the result. That was not read.

Source: input group record [flb_opentelemetry_logs_proto.c:588-700](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/src/opentelemetry/flb_opentelemetry_logs_proto.c#L588-L700), input log attributes [flb_opentelemetry_logs_proto.c:402-412](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/src/opentelemetry/flb_opentelemetry_logs_proto.c#L402-L412), resource sent [opentelemetry_logs.c:1445-1446](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_opentelemetry/opentelemetry_logs.c#L1445-L1446), scope sent [opentelemetry_logs.c:1564-1571](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_opentelemetry/opentelemetry_logs.c#L1564-L1571), log attributes and IDs sent [opentelemetry_logs.c:725-833](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_opentelemetry/opentelemetry_logs.c#L725-L833), body [opentelemetry_logs.c:319-360](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_opentelemetry/opentelemetry_logs.c#L319-L360)
