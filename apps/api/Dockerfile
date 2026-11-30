FROM python:3.13-slim
WORKDIR /api

COPY --from=ghcr.io/astral-sh/uv:0.13.7 /uv /uvx /bin/
RUN groupadd -r -g 10001 api && useradd -r -u 10001 -g api api

COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project

COPY . .
RUN uv sync --locked --no-dev

ENV PATH="/api/.venv/bin:$PATH" \
  CORS_ORIGINS=http://localhost:8080

EXPOSE 8000
USER 10001:10001
CMD ["uvicorn", "ledger_api.main:app", "--host", "0.0.0.0", "--port", "8000"]
