# Splunk: how OTLP is stored

This covers the Splunk platform (Splunk Enterprise and Splunk Cloud), reached through `splunk_hec`, the Splunk exporter in the OTel Collector. It sends all three signals to Splunk's HTTP Event Collector (HEC).

Splunk itself is closed source, so this shows what is **sent** to it. What Splunk does after receiving the data was not checked.

Splunk Observability Cloud is a separate product, see [below](#splunk-observability-cloud).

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

```json
{
  "time": 1760000000,
  "host": "unknown",
  "event": "cart updated",
  "fields": {
    "trace_id": "0af7651916cd43dd8448eb211c80319c",
    "span_id": "b7ad6b7169203331",
    "otel.log.severity.text": "INFO",
    "otel.log.severity.number": 9,
    "service.name": "cart-worker",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "staging",
    "environment": "canary",
    "team": "cart",
    "order.id": 42
  }
}
```

### Traces

```json
{
  "time": 1760000000,
  "host": "unknown",
  "event": {
    "trace_id": "0af7651916cd43dd8448eb211c80319c",
    "span_id": "b7ad6b7169203331",
    "parent_span_id": "",
    "name": "POST /cart",
    "attributes": {
      "service.name": "cart-worker",
      "deployment.environment.name": "staging",
      "environment": "canary",
      "team": "cart",
      "http.request.method": "POST",
      "http.route": "/cart"
    },
    "end_time": 1760000000050000000,
    "kind": "SPAN_KIND_SERVER",
    "status": {
      "message": "",
      "code": "STATUS_CODE_UNSET"
    },
    "start_time": 1760000000000000000
  },
  "fields": {
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "environment": "prod",
    "team": "payments"
  }
}
```

### Metrics

```json
{
  "time": 1760000000,
  "host": "unknown",
  "event": "metric",
  "fields": {
    "metric_name:http.server.requests": 42,
    "metric_type": "Sum",
    "service.name": "cart-worker",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "staging",
    "environment": "canary",
    "team": "cart",
    "http.request.method": "POST"
  }
}
```

### What you see

| Key | Logs and metrics | Traces |
|---|---|---|
| `service.name` | `cart-worker`; `checkout` and `cart-lib` are lost | field `checkout`, span `attributes` has `cart-worker`; `cart-lib` is lost |
| `deployment.environment.name` | `staging`; `production` is lost | field `production`, span `attributes` has `staging` |
| `environment` | `canary`; `prod` and `test` are lost | field `prod`, span `attributes` has `canary`; `test` is lost |
| `service.version` | `1.4.2`; the scope value `0.9.0` is lost | field `1.4.2`; the scope value `0.9.0` is lost |
| `team` | `cart`; `payments` and `platform` are lost | field `payments`, span `attributes` has `cart`; `platform` is lost |

- **The scope is never sent**: not its name, version or attributes.
- **Logs and metrics merge** resource and record into one flat list, and the record wins.
- **Traces keep them apart:** resource attributes are in `fields`, span attributes stay inside the event.
- So the same field means different things: `service.name` is `cart-worker` on logs and metrics, but `checkout` on traces.
- Dots in names are kept. Trace ID and span ID are named `trace_id` and `span_id` in logs and traces.
- `host.name` becomes `host`. Without it, `host` is `unknown`.
- A log without a body is not sent. Exponential histograms are not sent.
- In metrics every attribute becomes text.

Source: logs [logs_to_splunk.go:25-97](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/logs_to_splunk.go#L25-L97), metrics [metrics_to_splunk.go:55-94](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/metrics_to_splunk.go#L55-L94), record over resource [metrics_to_splunk.go:244-248](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/metrics_to_splunk.go#L244-L248), traces [traces_to_splunk.go:50-81](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/traces_to_splunk.go#L50-L81), span fields [traces_to_splunk.go:111-123](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/traces_to_splunk.go#L111-L123), `host` mapping [common.go:46-53](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/splunk/common.go#L46-L53)

## Splunk Observability Cloud

- **Metrics:** the `signalfx` exporter sends resource and data point attributes as one list of dimensions. It does not remove duplicates, so `team` is sent twice: `payments`, then `cart`. Which one the backend keeps is unknown. The scope is lost. [from_metrics.go:39-56](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/signalfx/from_metrics.go#L39-L56), [from_metrics.go:260-275](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/1aeb44ed34affbfe6c6dcd4ab3774aa5e6badae2/pkg/translator/signalfx/from_metrics.go#L260-L275)
- **Traces and logs:** not read.
