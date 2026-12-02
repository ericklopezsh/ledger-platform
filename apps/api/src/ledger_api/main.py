import hashlib
import hmac
import logging
import os
from datetime import UTC, datetime
from decimal import Decimal
from pathlib import Path
from uuid import UUID, uuid4

from fastapi import APIRouter, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

# Config comes from the environment so the same image runs everywhere (12-factor III).
LOG_LEVEL = os.environ.get("LOG_LEVEL", "INFO").upper()
APP_VERSION = os.environ.get("APP_VERSION", "dev")
# Comma-separated browser origins allowed to call the API. Empty means none.
CORS_ORIGINS = [o.strip() for o in os.environ.get("CORS_ORIGINS", "").split(",") if o.strip()]
# File mounted by the Secrets Store CSI driver from Key Vault. The value never
# goes through an env var, the pod spec or a Kubernetes Secret.
SIGNING_KEY_FILE = os.environ.get("SIGNING_KEY_FILE", "/mnt/secrets/ledger-signing-key")

# No file handler: logs go to stderr and the container runtime collects them.
# With OpenTelemetry on (opentelemetry-instrument), its logging instrumentation
# configures the root logger first, adding trace_id/span_id to every line.
logging.basicConfig(
    level=LOG_LEVEL,
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
)
logger = logging.getLogger("ledger_api")


def load_signing_key(path: str) -> bytes | None:
    try:
        key = Path(path).read_bytes().strip()
    except OSError:
        return None
    return key or None


SIGNING_KEY = load_signing_key(SIGNING_KEY_FILE)


class TransactionIn(BaseModel):
    amount: Decimal = Field(gt=0, decimal_places=2)
    currency: str = Field(pattern=r"^[A-Z]{3}$", examples=["USD"])
    description: str = Field(default="", max_length=200)


class Transaction(TransactionIn):
    id: UUID
    created_at: datetime
    # HMAC-SHA256 of id|amount|currency with the Key Vault key; null when no key is mounted.
    signature: str | None = None


def sign(tx_id: UUID, amount: Decimal, currency: str) -> str | None:
    if SIGNING_KEY is None:
        return None
    message = f"{tx_id}|{amount}|{currency}".encode()
    return hmac.new(SIGNING_KEY, message, hashlib.sha256).hexdigest()


# In-memory on purpose: the app is not the point, the platform around it is.
# Data dies with the pod, so run a single replica until a database is added.
_transactions: dict[UUID, Transaction] = {}

router = APIRouter()


@router.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok", "version": APP_VERSION, "signing": "on" if SIGNING_KEY else "off"}


@router.post("/transactions", status_code=201)
def create_transaction(tx: TransactionIn) -> Transaction:
    tx_id = uuid4()
    stored = Transaction(
        id=tx_id,
        created_at=datetime.now(UTC),
        signature=sign(tx_id, tx.amount, tx.currency),
        **tx.model_dump(),
    )
    _transactions[stored.id] = stored
    logger.info("transaction created id=%s amount=%s %s", stored.id, stored.amount, stored.currency)
    return stored


@router.get("/transactions")
def list_transactions() -> list[Transaction]:
    return list(_transactions.values())


@router.get("/transactions/{tx_id}")
def get_transaction(tx_id: UUID) -> Transaction:
    if tx_id not in _transactions:
        logger.warning("transaction not found id=%s", tx_id)
        raise HTTPException(status_code=404, detail="transaction not found")
    return _transactions[tx_id]


app = FastAPI(title="ledger-api", version=APP_VERSION)
app.add_middleware(CORSMiddleware, allow_origins=CORS_ORIGINS, allow_methods=["GET", "POST"], allow_headers=["content-type"])
# Same routes at / (probes, local runs) and /api (behind the ingress, which forwards
# /api/* unchanged). Avoids an ingress rewrite rule that differs per controller.
app.include_router(router)
app.include_router(router, prefix="/api", include_in_schema=False)
logger.info(
    "ledger-api starting, version=%s cors_origins=%s signing=%s",
    APP_VERSION,
    CORS_ORIGINS,
    "on" if SIGNING_KEY else "off",
)
