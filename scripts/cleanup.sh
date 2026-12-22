#!/usr/bin/env bash
# Usage: cleanup.sh <dockerhub user>
# Removes only what this project created.
set -uo pipefail
kubectl delete namespace shop monitoring --ignore-not-found --timeout=180s
kubectl delete pv shop-db-pv --ignore-not-found
kubectl delete clusterrole,clusterrolebinding shop-monitoring --ignore-not-found
minikube ssh -- sudo rm -rf /data/shop-db </dev/null
docker rm -f shop-shots 2>/dev/null || true
for s in products orders web; do
  docker images -q "$1/shop-$s" | sort -u | xargs -r docker rmi -f
done
minikube image ls | grep "$1/shop-" | xargs -r minikube image rm || true
echo "== Remaining project resources (should be empty) =="
kubectl get ns shop monitoring --ignore-not-found
kubectl get pv --no-headers 2>/dev/null | grep shop || true
docker images --format "{{.Repository}}:{{.Tag}}" | grep "/shop-" || true
minikube image ls | grep "$1/shop-" || true
