# Jaeger: how OTLP traces are stored

Jaeger stores traces only. The result depends on the storage you choose.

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
      "team": "cart",
      "http.request.method": "POST",
      "http.route": "/cart"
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

### Traces, in-memory storage (default)

The OTLP structure is kept, so all values stay on their own level:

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
  "span": {
    "name": "POST /cart",
    "kind": "Server",
    "attributes": {
      "service.name": "cart-worker",
      "deployment.environment.name": "staging",
      "team": "cart",
      "http.request.method": "POST",
      "http.route": "/cart"
    }
  }
}
```

### Traces, Elasticsearch storage

```json
{
  "traceID": "0af7651916cd43dd8448eb211c80319c",
  "spanID": "b7ad6b7169203331",
  "operationName": "POST /cart",
  "startTime": 1760000000000000,
  "duration": 50000,
  "tags": [
    {
      "key": "otel.scope.name",
      "type": "string",
      "value": "github.com/acme/cart-lib"
    },
    {
      "key": "otel.scope.version",
      "type": "string",
      "value": "0.9.0"
    },
    {
      "key": "service.name",
      "type": "string",
      "value": "cart-worker"
    },
    {
      "key": "deployment.environment.name",
      "type": "string",
      "value": "staging"
    },
    {
      "key": "team",
      "type": "string",
      "value": "cart"
    },
    {
      "key": "http.request.method",
      "type": "string",
      "value": "POST"
    },
    {
      "key": "http.route",
      "type": "string",
      "value": "/cart"
    },
    {
      "key": "span.kind",
      "type": "string",
      "value": "server"
    }
  ],
  "process": {
    "serviceName": "checkout",
    "tags": [
      {
        "key": "service.version",
        "type": "string",
        "value": "1.4.2"
      },
      {
        "key": "service.instance.id",
        "type": "string",
        "value": "checkout-1"
      },
      {
        "key": "deployment.environment.name",
        "type": "string",
        "value": "production"
      },
      {
        "key": "team",
        "type": "string",
        "value": "payments"
      }
    ]
  }
}
```

### Traces, ClickHouse storage

```json
{
  "service_name": "checkout",
  "resource_str_attributes": {
    "service.name": "checkout",
    "service.version": "1.4.2",
    "service.instance.id": "checkout-1",
    "deployment.environment.name": "production",
    "team": "payments"
  },
  "scope_name": "github.com/acme/cart-lib",
  "scope_version": "0.9.0",
  "scope_str_attributes": {
    "service.version": "0.9.0",
    "team": "platform"
  },
  "str_attributes": {
    "service.name": "cart-worker",
    "deployment.environment.name": "staging",
    "team": "cart",
    "http.request.method": "POST",
    "http.route": "/cart"
  }
}
```

The attribute columns are shown as maps for reading. `service.name` is stored twice: in its own column and in the resource attributes.

### What you see

| Key | In-memory | Elasticsearch | ClickHouse |
|---|---|---|---|
| `service.name` | service is `checkout`; span has `cart-worker` | service is `checkout`; tag has `cart-worker` | service is `checkout`; span has `cart-worker` |
| `deployment.environment.name` | both kept | both kept | both kept |
| `service.version` | both kept | `1.4.2`; **`0.9.0` lost** | both kept |
| `team` | all three kept | `cart` and `payments`; **`platform` lost** | all three kept |

- The service list shows `checkout`. `cart-worker` can only be found as a tag.
- A tag search for `team=cart` and one for `team=payments` both find this span, because span and resource are both searched.

Source: default storage [all-in-one.yaml:39-41](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/cmd/jaeger/internal/all-in-one.yaml#L39-L41), search [filter.go:846-854](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/memory/filter.go#L846-L854), process [to_dbmodel.go:87-105](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/elasticsearch/tracestore/to_dbmodel.go#L87-L105), tags [to_dbmodel.go:175-227](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/elasticsearch/tracestore/to_dbmodel.go#L175-L227), scope [to_dbmodel.go:345-365](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/elasticsearch/tracestore/to_dbmodel.go#L345-L365), ClickHouse [writer.go:61-65](https://github.com/jaegertracing/jaeger/blob/b5f81b7244bc2833543732204fd2cb159dd10bce/internal/storage/v2/clickhouse/tracestore/writer.go#L61-L65)
