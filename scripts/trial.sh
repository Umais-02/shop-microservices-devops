#!/usr/bin/env bash
# Runs the delivery steps with local images (no DockerHub), to check a new server.
set -euo pipefail
cd "$(dirname "$0")/.."
export REGISTRY_USER=local TAG=0.0.1 QUICK=1
rm -rf evidence reports
for s in products orders web; do docker build -q --build-arg APP_VERSION=$TAG -t local/shop-$s:$TAG services/$s; done
docker build -q --build-arg APP_VERSION=0.0.2 -t local/shop-web:0.0.2 services/web
step() { echo; echo "##### $1"; shift; "$@" && echo "STEP OK" ; }
step functional bash scripts/functional-tests.sh
minikube image load local/shop-products:$TAG local/shop-orders:$TAG local/shop-web:$TAG local/shop-web:0.0.2
step deploy bash scripts/deploy.sh local $TAG
step monitoring bash scripts/monitoring.sh
step resilience bash scripts/resilience.sh local 0.0.2
step load bash scripts/load-test.sh
step capture bash scripts/capture.sh
step cleanup bash scripts/cleanup.sh local
echo "TRIAL COMPLETE"
