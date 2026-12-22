from unittest.mock import Mock, patch

import pytest
import requests
from app import create_app


@pytest.fixture
def client(tmp_path):
    return create_app(f"sqlite:///{tmp_path}/t.db", "http://products").test_client()


def reply(status, body):
    return Mock(status_code=status, json=lambda: body)


def test_order_is_stored(client):
    product = {"product": {"id": 1, "name": "Keyboard", "price": 79.0}}
    with patch("app.requests.post", return_value=reply(200, product)) as post:
        res = client.post("/orders", json={"product_id": 1, "quantity": 2})
    assert res.status_code == 201 and res.get_json()["total"] == 158.0
    assert post.call_args.args[0] == "http://products/products/1/reserve"
    assert client.get("/orders").get_json()[0]["product_name"] == "Keyboard"


def test_out_of_stock_creates_no_order(client):
    with patch("app.requests.post", return_value=reply(409, {"error": "not enough stock"})):
        assert client.post("/orders", json={"product_id": 4, "quantity": 1}).status_code == 409
    assert client.get("/orders").get_json() == []


def test_products_outage_is_503(client):
    with patch("app.requests.post", side_effect=requests.ConnectionError):
        assert client.post("/orders", json={"product_id": 1, "quantity": 1}).status_code == 503


@pytest.mark.parametrize("body", [{}, {"product_id": 1, "quantity": 0}, {"product_id": "x", "quantity": 1}])
def test_invalid_order_is_400(client, body):
    assert client.post("/orders", json=body).status_code == 400
