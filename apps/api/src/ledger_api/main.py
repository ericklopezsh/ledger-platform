import logging
import os
from datetime import datetime, timezone
from decimal import Decimal
from uuid import UUID, uuid4

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

# Config comes from the environment so the same image runs everywhere (12-factor III).
LOG_LEVEL = os.environ.get("LOG_LEVEL", "INFO").upper()
APP_VERSION = os.environ.get("APP_VERSION", "dev")
# Comma-separated browser origins allowed to call the API. Empty means none.
CORS_ORIGINS = [o.strip() for o in os.environ.get("CORS_ORIGINS", "").split(",") if o.strip()]

# No file handler: logs go to stderr and the container runtime collects them.
logging.basicConfig(
    level=LOG_LEVEL,
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
)
logger = logging.getLogger("ledger_api")

app = FastAPI(title="ledger-api", version=APP_VERSION)
app.add_middleware(CORSMiddleware, allow_origins=CORS_ORIGINS, allow_methods=["GET", "POST"], allow_headers=["content-type"])
logger.info("ledger-api starting, version=%s cors_origins=%s", APP_VERSION, CORS_ORIGINS)


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok", "version": APP_VERSION}


class TransactionIn(BaseModel):
    amount: Decimal = Field(gt=0, decimal_places=2)
    currency: str = Field(pattern=r"^[A-Z]{3}$", examples=["USD"])
    description: str = Field(default="", max_length=200)


class Transaction(TransactionIn):
    id: UUID
    created_at: datetime


# In-memory on purpose: the app is not the point, the platform around it is.
# Data dies with the pod, so run a single replica until a database is added.
_transactions: dict[UUID, Transaction] = {}


@app.post("/transactions", status_code=201)
def create_transaction(tx: TransactionIn) -> Transaction:
    stored = Transaction(id=uuid4(), created_at=datetime.now(timezone.utc), **tx.model_dump())
    _transactions[stored.id] = stored
    logger.info("transaction created id=%s amount=%s %s", stored.id, stored.amount, stored.currency)
    return stored


@app.get("/transactions")
def list_transactions() -> list[Transaction]:
    return list(_transactions.values())


@app.get("/transactions/{tx_id}")
def get_transaction(tx_id: UUID) -> Transaction:
    if tx_id not in _transactions:
        raise HTTPException(status_code=404, detail="transaction not found")
    return _transactions[tx_id]
