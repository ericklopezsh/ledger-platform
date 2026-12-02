FROM python:3.13-slim
WORKDIR /api

COPY --from=ghcr.io/astral-sh/uv:0.13.7 /uv /uvx /bin/
RUN groupadd -r -g 10001 api && useradd -r -u 10001 -g api api

COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project

COPY . .
RUN uv sync --locked --no-dev

# OpenTelemetry is configured only by env. Off by default (local runs, CI tests);
# the cluster sets OTEL_SDK_DISABLED=false and OTEL_EXPORTER_OTLP_ENDPOINT.
ENV PATH="/api/.venv/bin:$PATH" \
  CORS_ORIGINS=http://localhost:8080 \
  OTEL_SDK_DISABLED=true \
  OTEL_SERVICE_NAME=ledger-api \
  OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf \
  OTEL_TRACES_EXPORTER=otlp \
  OTEL_METRICS_EXPORTER=otlp \
  OTEL_LOGS_EXPORTER=otlp \
  OTEL_PYTHON_LOG_CORRELATION=true \
  PYTHONUNBUFFERED=1

EXPOSE 8000
USER 10001:10001
# opentelemetry-instrument wraps uvicorn and loads the installed instrumentations
# (FastAPI, logging). With OTEL_SDK_DISABLED=true it is a no-op.
CMD ["opentelemetry-instrument", "uvicorn", "ledger_api.main:app", "--host", "0.0.0.0", "--port", "8000"]
