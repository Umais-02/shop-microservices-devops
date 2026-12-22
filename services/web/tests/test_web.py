from unittest.mock import Mock, patch

import pytest
import requests
from app import create_app


@pytest.fixture
def client():
    return create_app("http://products", "http://orders").test_client()


def reply(status, body):
    return Mock(status_code=status, json=lambda: body, raise_for_status=lambda: None)


def test_home_shows_products_and_orders(client):
    pages = [reply(200, [{"id": 1, "name": "Keyboard", "price": 79, "stock": 5}]),
             reply(200, [{"id": 7, "product_name": "Mouse", "quantity": 1, "total": 29}])]
    with patch("app.requests.get", side_effect=pages):
        html = client.get("/").get_data(as_text=True)
    assert "Keyboard" in html and "#7" in html


def test_home_is_503_when_backend_is_down(client):
    with patch("app.requests.get", side_effect=requests.ConnectionError):
        assert client.get("/").status_code == 503


def test_buy_redirects_with_confirmation(client):
    body = {"id": 3, "product_name": "Mouse", "quantity": 1}
    with patch("app.requests.post", return_value=reply(201, body)):
        res = client.post("/buy", data={"product_id": "1", "quantity": "1"})
    assert res.status_code == 302 and "message=" in res.location


def test_buy_reports_failure(client):
    with patch("app.requests.post", return_value=reply(409, {"error": "not enough stock"})):
        assert "error=" in client.post("/buy", data={"product_id": "4", "quantity": "1"}).location


def test_buy_rejects_bad_quantity(client):
    assert "error=" in client.post("/buy", data={"product_id": "1", "quantity": "abc"}).location
