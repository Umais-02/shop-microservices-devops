"""Web front end: renders pages from the products and orders services."""
import os
import time

import requests
from flask import Flask, Response, g, jsonify, redirect, render_template, request, url_for
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

REQUESTS = Counter("http_requests_total", "HTTP requests", ["service", "method", "endpoint", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Response time", ["service", "endpoint"])


def create_app(products_url=None, orders_url=None):
    app = Flask(__name__)
    products_url = products_url or os.getenv("PRODUCTS_URL", "http://products:5001")
    orders_url = orders_url or os.getenv("ORDERS_URL", "http://orders:5002")
    version = os.getenv("APP_VERSION", "dev")

    @app.before_request
    def start_timer():
        g.start = time.perf_counter()

    @app.after_request
    def record(response):
        endpoint = request.endpoint or "unknown"
        if endpoint not in ("metrics", "health"):
            REQUESTS.labels("web", request.method, endpoint, response.status_code).inc()
            LATENCY.labels("web", endpoint).observe(time.perf_counter() - g.start)
        return response

    @app.get("/metrics")
    def metrics():
        return Response(generate_latest(), content_type=CONTENT_TYPE_LATEST)

    @app.get("/health")
    def health():
        return jsonify(status="ok", version=version)

    @app.get("/")
    def index():
        try:
            items = requests.get(f"{products_url}/products", timeout=5)
            recent = requests.get(f"{orders_url}/orders", timeout=5)
            items.raise_for_status()
            recent.raise_for_status()
        except requests.RequestException:
            return render_template("index.html", products=[], orders=[], version=version,
                                   error="The shop is temporarily unavailable."), 503
        return render_template("index.html", products=items.json(), orders=recent.json(), version=version,
                               message=request.args.get("message"), error=request.args.get("error"))

    @app.post("/buy")
    def buy():
        try:
            order = {"product_id": int(request.form["product_id"]), "quantity": int(request.form["quantity"])}
        except (KeyError, ValueError):
            return redirect(url_for("index", error="Please enter a valid quantity."))
        try:
            reply = requests.post(f"{orders_url}/orders", json=order, timeout=10)
        except requests.RequestException:
            return redirect(url_for("index", error="Orders are temporarily unavailable."))
        body = reply.json()
        if reply.status_code == 201:
            return redirect(url_for("index", message=f"Order #{body['id']} placed: "
                                    f"{body['quantity']} x {body['product_name']}"))
        return redirect(url_for("index", error=f"Order failed: {body.get('error', 'unknown error')}"))

    return app
