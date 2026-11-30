# 0007 · Observability inside the cluster (OTel Collector + Grafana LGTM)

**Status:** accepted

## Context
Azure's managed options (Container Insights, Managed Prometheus, Application Insights) bill per GB ingested and take time to wire. The goal is to show the three signals correlated, not to run a production backend.

## Decision
The api is instrumented with the OpenTelemetry SDK and sends OTLP to an OpenTelemetry Collector (Helm, namespace `observability`). The Collector exports to Grafana LGTM (one pod: Tempo for traces, Loki for logs, Prometheus for metrics, Grafana).

## Consequences
- No ingestion cost; everything goes away with the cluster (no history between sessions).
- LGTM is a single-pod, non-HA stack: fine for a lab, not for production.
- The app only knows OTLP and the Collector address: switching to Azure Monitor later is a Collector exporter change, not an app change.
