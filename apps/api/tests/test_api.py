import hashlib
import hmac
from decimal import Decimal

import pytest
from fastapi.testclient import TestClient

from ledger_api import main


@pytest.fixture
def client():
    main._transactions.clear()
    return TestClient(main.app)


@pytest.mark.parametrize("prefix", ["", "/api"])
def test_health(client, prefix):
    r = client.get(f"{prefix}/health")
    assert r.status_code == 200
    assert r.json()["status"] == "ok"


def test_create_list_get(client):
    r = client.post("/transactions", json={"amount": "12.50", "currency": "USD", "description": "coffee"})
    assert r.status_code == 201
    tx = r.json()
    assert tx["amount"] == "12.50"

    assert [t["id"] for t in client.get("/api/transactions").json()] == [tx["id"]]
    assert client.get(f"/transactions/{tx['id']}").json()["description"] == "coffee"


def test_get_missing_is_404(client):
    assert client.get("/transactions/00000000-0000-0000-0000-000000000000").status_code == 404


@pytest.mark.parametrize(
    "body",
    [
        {"amount": "0", "currency": "USD"},
        {"amount": "-1", "currency": "USD"},
        {"amount": "1.001", "currency": "USD"},
        {"amount": "1", "currency": "usd"},
        {"amount": "1", "currency": "USD", "description": "x" * 201},
    ],
)
def test_rejects_invalid(client, body):
    assert client.post("/transactions", json=body).status_code == 422


def test_unsigned_without_key(client, monkeypatch):
    monkeypatch.setattr(main, "SIGNING_KEY", None)
    assert client.post("/transactions", json={"amount": "1", "currency": "EUR"}).json()["signature"] is None


def test_signed_with_key(client, monkeypatch, tmp_path):
    key_file = tmp_path / "ledger-signing-key"
    key_file.write_text("s3cret\n")
    key = main.load_signing_key(str(key_file))
    assert key == b"s3cret"
    monkeypatch.setattr(main, "SIGNING_KEY", key)

    tx = client.post("/transactions", json={"amount": "1.50", "currency": "EUR"}).json()
    expected = hmac.new(key, f"{tx['id']}|{Decimal('1.50')}|EUR".encode(), hashlib.sha256).hexdigest()
    assert tx["signature"] == expected
    assert client.get("/health").json()["signing"] == "on"


def test_missing_key_file():
    assert main.load_signing_key("/nonexistent/key") is None
