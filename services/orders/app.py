"""Orders: reserves stock through the products service, then stores the order."""
import os
import time

import requests
from flask import Flask, Response, g, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from sqlalchemy import Column, Integer, MetaData, Numeric, String, Table, create_engine, select, text

REQUESTS = Counter("http_requests_total", "HTTP requests", ["service", "method", "endpoint", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Response time", ["service", "endpoint"])

metadata = MetaData()
orders = Table(
    "orders", metadata,
    Column("id", Integer, primary_key=True, autoincrement=True),
    Column("product_id", Integer, nullable=False),
    Column("product_name", String(80), nullable=False),
    Column("quantity", Integer, nullable=False),
    Column("total", Numeric(12, 2), nullable=False),
)


def create_app(database_url=None, products_url=None):
    app = Flask(__name__)
    engine = create_engine(database_url or os.environ["DATABASE_URL"], pool_pre_ping=True)
    products_url = products_url or os.getenv("PRODUCTS_URL", "http://products:5001")
    with engine.begin() as db:
        if engine.dialect.name == "postgresql":
            db.execute(text("SELECT pg_advisory_xact_lock(1002)"))
        metadata.create_all(db)

    @app.before_request
    def start_timer():
        g.start = time.perf_counter()

    @app.after_request
    def record(response):
        endpoint = request.endpoint or "unknown"
        if endpoint not in ("metrics", "health"):
            REQUESTS.labels("orders", request.method, endpoint, response.status_code).inc()
            LATENCY.labels("orders", endpoint).observe(time.perf_counter() - g.start)
        return response

    @app.get("/metrics")
    def metrics():
        return Response(generate_latest(), content_type=CONTENT_TYPE_LATEST)

    @app.get("/health")
    def health():
        with engine.connect() as db:
            db.execute(text("SELECT 1"))
        return jsonify(status="ok", version=os.getenv("APP_VERSION", "dev"))

    @app.get("/orders")
    def list_orders():
        with engine.connect() as db:
            rows = db.execute(select(orders).order_by(orders.c.id.desc()).limit(10)).all()
        return jsonify([{"id": r.id, "product_id": r.product_id, "product_name": r.product_name,
                         "quantity": r.quantity, "total": float(r.total)} for r in rows])

    @app.post("/orders")
    def create_order():
        body = request.get_json(silent=True) or {}
        pid, qty = body.get("product_id"), body.get("quantity")
        if type(pid) is not int or type(qty) is not int or qty < 1:
            return jsonify(error="product_id and a positive quantity are required"), 400
        try:
            reply = requests.post(f"{products_url}/products/{pid}/reserve", json={"quantity": qty}, timeout=5)
        except requests.RequestException:
            return jsonify(error="products service unavailable"), 503
        if reply.status_code != 200:
            code = reply.status_code if reply.status_code in (400, 404, 409) else 502
            message = reply.json().get("error") if code != 502 else "products service failed"
            return jsonify(error=message), code
        product = reply.json()["product"]
        total = round(product["price"] * qty, 2)
        with engine.begin() as db:
            order_id = db.execute(orders.insert().values(
                product_id=pid, product_name=product["name"], quantity=qty, total=total)).inserted_primary_key[0]
        return jsonify(id=order_id, product_name=product["name"], quantity=qty, total=total), 201

    return app
