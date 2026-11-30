# platform/otel · observability

**Status:** planned. Why this stack: [ADR 0007](../../docs/adr/0007-in-cluster-observability.md).

```mermaid
flowchart LR
  api["ledger-api<br/>OTel SDK (FastAPI auto-instrumentation)"] -- "OTLP gRPC :4317" --> col["OTel Collector<br/>ns observability"]
  col -- "traces" --> tempo[Tempo]
  col -- "metrics" --> prom[Prometheus]
  col -- "logs" --> loki[Loki]
  tempo & prom & loki --> graf["Grafana<br/>(port-forward)"]
```

```
collector-values.yaml     opentelemetry-collector chart: OTLP receiver, batch, k8sattributes, exporter → LGTM
lgtm.yaml                 grafana/otel-lgtm Deployment + Service (single pod, lab only)
```

**App side** (`apps/api`): `opentelemetry-instrumentation-fastapi`, configured only by env (`OTEL_SERVICE_NAME`, `OTEL_EXPORTER_OTLP_ENDPOINT`), so the image doesn't know where telemetry goes. Logs carry `trace_id` for correlation.

**Done when:** one slow request can be followed from its trace in Tempo to its log lines in Loki, and request rate/latency show in Prometheus.
