# platform/otel · observability

**Status:** code written, not applied yet. Why this stack: [ADR 0007](../../docs/adr/0007-in-cluster-observability.md).

```mermaid
flowchart LR
  api["ledger-api<br/>OTel SDK (FastAPI auto-instrumentation)"] -- "OTLP/HTTP :4318" --> col["OTel Collector<br/>ns observability"]
  col -- "traces" --> tempo[Tempo]
  col -- "metrics" --> prom[Prometheus]
  col -- "logs" --> loki[Loki]
  tempo & prom & loki --> graf["Grafana<br/>(port-forward)"]
```

```
collector-values.yaml     opentelemetry-collector chart: OTLP receiver, memory_limiter, k8s_attributes, batch, exporter → LGTM
lgtm.yaml                 grafana/otel-lgtm Deployment + Service (single pod, lab only; image tag from ../versions.env)
```

**App side** (`apps/api`): the image runs `opentelemetry-instrument uvicorn …` with the FastAPI and logging instrumentations, configured only by env. Off in the image (`OTEL_SDK_DISABLED=true`), on in the chart's ConfigMap together with `OTEL_EXPORTER_OTLP_ENDPOINT`. OTLP/HTTP instead of gRPC keeps `grpcio` out of the image. Logs carry `trace_id`/`span_id` on stdout and go to Loki over OTLP.

**Done when:** one slow request can be followed from its trace in Tempo to its log lines in Loki, and request rate/latency show in Prometheus.
