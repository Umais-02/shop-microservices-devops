import pytest
from app import create_app


@pytest.fixture
def client(tmp_path):
    return create_app(f"sqlite:///{tmp_path}/t.db").test_client()


def test_lists_seeded_products(client):
    assert len(client.get("/products").get_json()) == 4


def test_unknown_product_is_404(client):
    assert client.get("/products/99").status_code == 404


def test_reserve_reduces_stock(client):
    before = client.get("/products/1").get_json()["stock"]
    assert client.post("/products/1/reserve", json={"quantity": 3}).status_code == 200
    assert client.get("/products/1").get_json()["stock"] == before - 3


def test_out_of_stock_is_rejected(client):
    assert client.post("/products/4/reserve", json={"quantity": 1}).status_code == 409


@pytest.mark.parametrize("qty", [0, -1, "2", None, True])
def test_bad_quantity_is_rejected(client, qty):
    assert client.post("/products/1/reserve", json={"quantity": qty}).status_code == 400


def test_health_and_metrics(client):
    client.get("/products")
    assert client.get("/health").get_json()["status"] == "ok"
    assert b"http_requests_total" in client.get("/metrics").data
