# Fluent Bit: how OTLP logs reach Elasticsearch

Fluent Bit has no storage of its own. This covers its OpenTelemetry input sent to its Elasticsearch output (`es`), logs only.

Defaults and conflict rules of all projects: [COMPARISON.md](../COMPARISON.md).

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
      "team": "payments"
    }
  },
  "scope": {
    "name": "github.com/acme/cart-lib",
    "version": "0.9.0",
    "attributes": {
      "service.version": "0.9.0",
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
      "team": "cart",
      "order.id": 42
    }
  }
}
```

| Key | Resource | Scope | Record |
|---|---|---|---|
| `service.name` | `checkout` | - | `cart-worker` |
| `deployment.environment.name` | `production` | - | `staging` |
| `service.version` | `1.4.2` | `0.9.0` | - |
| `team` | `payments` | `platform` | `cart` |

Why these on the scope: a library can put its own version in `service.version`, and its owning team in `team`. `team` is the only key set on all three.

### Logs

Index `fluent-bit`:

```json
{
  "@timestamp": "2025-10-09T08:53:20.000Z",
  "log": "cart updated"
}
```

### What you see

| Key | Value kept | Lost |
|---|---|---|
| `service.name` | - | `checkout`, `cart-worker` |
| `deployment.environment.name` | - | `production`, `staging` |
| `service.version` | - | `1.4.2`, `0.9.0` |
| `team` | - | `payments`, `platform`, `cart` |
| trace and span ID, severity | - | all |

- **There is no conflict because nothing is kept.** Only the body and the time are sent.
- **These logs cannot be correlated with any other signal by default**, not even by trace ID.
- If the body is a map instead of text, its keys become the document fields.
- Fluent Bit still holds the attributes as metadata. The Elasticsearch output just does not read it.

Source: body [flb_opentelemetry_logs_proto.c:781-815](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/src/opentelemetry/flb_opentelemetry_logs_proto.c#L781-L815), output reads only the body [es.c:923](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_es/es.c#L923), time field [es.c:958-960](https://github.com/fluent/fluent-bit/blob/e7117a6d3b8dbec1bc51e73d56793377e80e5fc1/plugins/out_es/es.c#L958-L960)
