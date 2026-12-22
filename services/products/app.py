"""Product catalogue: owns products and stock."""
import os
import time

from flask import Flask, Response, g, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from sqlalchemy import Column, Integer, MetaData, Numeric, String, Table, create_engine, select, text, update

REQUESTS = Counter("http_requests_total", "HTTP requests", ["service", "method", "endpoint", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Response time", ["service", "endpoint"])

metadata = MetaData()
products = Table(
    "products", metadata,
    Column("id", Integer, primary_key=True),
    Column("name", String(80), nullable=False),
    Column("price", Numeric(10, 2), nullable=False),
    Column("stock", Integer, nullable=False),
)
SEED = [
    {"id": 1, "name": "Mechanical Keyboard", "price": 79, "stock": 100000},
    {"id": 2, "name": "Wireless Mouse", "price": 29, "stock": 100000},
    {"id": 3, "name": "USB-C Hub", "price": 45, "stock": 100000},
    {"id": 4, "name": "Limited Edition Headset", "price": 199, "stock": 0},
]


def as_dict(row):
    return {"id": row.id, "name": row.name, "price": float(row.price), "stock": row.stock}


def create_app(database_url=None):
    app = Flask(__name__)
    engine = create_engine(database_url or os.environ["DATABASE_URL"], pool_pre_ping=True)

    def init_db():
        with engine.begin() as db:
            if engine.dialect.name == "postgresql":
                db.execute(text("SELECT pg_advisory_xact_lock(1001)"))  # replicas start together
            metadata.create_all(db)
            if db.execute(select(products.c.id).limit(1)).first() is None:
                db.execute(products.insert(), SEED)

    init_db()

    @app.before_request
    def start_timer():
        g.start = time.perf_counter()

    @app.after_request
    def record(response):
        endpoint = request.endpoint or "unknown"
        if endpoint not in ("metrics", "health"):
            REQUESTS.labels("products", request.method, endpoint, response.status_code).inc()
            LATENCY.labels("products", endpoint).observe(time.perf_counter() - g.start)
        return response

    @app.get("/metrics")
    def metrics():
        return Response(generate_latest(), content_type=CONTENT_TYPE_LATEST)

    @app.get("/health")
    def health():
        with engine.connect() as db:
            db.execute(text("SELECT 1"))
        return jsonify(status="ok", version=os.getenv("APP_VERSION", "dev"))

    @app.get("/products")
    def list_products():
        with engine.connect() as db:
            return jsonify([as_dict(r) for r in db.execute(select(products).order_by(products.c.id))])

    @app.get("/products/<int:pid>")
    def get_product(pid):
        with engine.connect() as db:
            row = db.execute(select(products).where(products.c.id == pid)).first()
        return jsonify(as_dict(row)) if row else (jsonify(error="product not found"), 404)

    @app.post("/products/<int:pid>/reserve")
    def reserve(pid):
        qty = (request.get_json(silent=True) or {}).get("quantity")
        if type(qty) is not int or qty < 1:
            return jsonify(error="quantity must be a positive integer"), 400
        with engine.begin() as db:
            row = db.execute(select(products).where(products.c.id == pid)).first()
            if row is None:
                return jsonify(error="product not found"), 404
            # The stock check is in the UPDATE, so parallel orders cannot oversell.
            done = db.execute(update(products)
                              .where(products.c.id == pid, products.c.stock >= qty)
                              .values(stock=products.c.stock - qty))
            if done.rowcount == 0:
                return jsonify(error="not enough stock"), 409
        return jsonify(product=as_dict(row), quantity=qty)

    return app
