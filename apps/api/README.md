# ledger-api

FastAPI service with an in-memory ledger. Deliberately small: it exists to give the platform something real to build, scan, sign, deploy and observe.

| Endpoint | Purpose |
|---|---|
| `GET /health` | Liveness/readiness probe target: `APP_VERSION` and whether the signing key is mounted |
| `POST /transactions` | Create a transaction (`amount`, `currency`, `description`); `signature` = HMAC-SHA256 with the Key Vault key |
| `GET /transactions[/{id}]` | List or fetch transactions |

## Platform contract

| Concern | How the app meets it |
|---|---|
| Routes | Served at `/` (probes, local) and under `/api` (behind the ingress, no rewrite) |
| Config | Environment only: `LOG_LEVEL`, `APP_VERSION`, `CORS_ORIGINS`, `SIGNING_KEY_FILE`, `OTEL_*` |
| Secret | Read from a file mounted by the Key Vault CSI driver; never an env var |
| Telemetry | `opentelemetry-instrument`: traces, metrics, logs over OTLP/HTTP; off unless `OTEL_SDK_DISABLED=false` |
| Logs | stdout/stderr, no files |
| Network | Binds `0.0.0.0:8000` |
| Security | Runs as UID `10001`, slim base image, `.dockerignore` allowlist |
| State | In memory: one replica until a database is added |

```bash
uv run uvicorn ledger_api.main:app --reload          # local
uv run pytest && uv run ruff check .                  # what ci.yml runs
docker build -t ledger-api:dev . && docker run --rm -p 8000:8000 ledger-api:dev
```
