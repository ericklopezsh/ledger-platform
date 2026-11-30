# ledger-api

FastAPI service with an in-memory ledger. Deliberately small: it exists to give the platform something real to build, scan, sign, deploy and observe.

| Endpoint | Purpose |
|---|---|
| `GET /health` | Liveness/readiness probe target, returns the running `APP_VERSION` |
| `POST /transactions` | Create a transaction (`amount`, `currency`, `description`) |
| `GET /transactions[/{id}]` | List or fetch transactions |

## Platform contract

| Concern | How the app meets it |
|---|---|
| Config | Environment only: `LOG_LEVEL`, `APP_VERSION`, `CORS_ORIGINS` |
| Logs | stdout/stderr, no files |
| Network | Binds `0.0.0.0:8000` |
| Security | Runs as UID `10001`, slim base image, `.dockerignore` allowlist |
| State | In memory: one replica until a database is added |

```bash
uv run uvicorn ledger_api.main:app --reload          # local
docker build -t ledger-api:dev . && docker run --rm -p 8000:8000 ledger-api:dev
```
