#!/usr/bin/env bash
# Needs REGISTRY_USER and TAG. Starts the stack with Selenium and runs the browser tests.
set -euo pipefail
mkdir -p reports
export DB_PASSWORD=$(openssl rand -hex 16)
trap 'docker compose -p shop-test -f docker-compose.test.yml down -v' EXIT
docker compose -p shop-test -f docker-compose.test.yml up -d
docker run --rm --network shop-test_default -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD:/w" -w /w python:3.12-slim sh -c '
  python -m venv /tmp/v && /tmp/v/bin/pip install -q --no-cache-dir -r functional-tests/requirements.txt || exit 1
  /tmp/v/bin/pytest -v -p no:cacheprovider functional-tests --junitxml=reports/functional.xml; rc=$?
  python scripts/html_report.py reports/functional.xml reports/functional.html reports/screenshots
  exit $rc'
