#!/usr/bin/env bash
# Screenshots of the app, Prometheus and Grafana, saved to evidence/.
set -euo pipefail
mkdir -p evidence
docker rm -f shop-shots >/dev/null 2>&1 || true
trap 'docker rm -f shop-shots >/dev/null 2>&1 || true' EXIT
docker run -d --name shop-shots --network minikube --network-alias shots --shm-size 1g selenium/standalone-chrome:131.0
docker run --rm --network minikube -u "$(id -u):$(id -g)" -e HOME=/tmp -e CLUSTER_IP="$(minikube ip)" -v "$PWD:/w" -w /w python:3.12-slim sh -c '
  python -m venv /tmp/v && /tmp/v/bin/pip install -q --no-cache-dir selenium==4.27.1 && /tmp/v/bin/python scripts/screenshots.py'
ls -l evidence/*.png
