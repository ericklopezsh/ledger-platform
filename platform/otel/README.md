# platform/otel · observability (planned)

- **App:** OpenTelemetry SDK in `ledger-api` (FastAPI auto-instrumentation), OTLP export.
- **Cluster:** OpenTelemetry Collector (Helm) receiving OTLP, exporting traces, metrics and logs.
- **Backends:** Managed Prometheus + Grafana, Application Insights / Log Analytics (watch ingestion cost per GB).
- **Use:** SLOs and alerts on the three signals; a trace from the web through the api for a slow request.
