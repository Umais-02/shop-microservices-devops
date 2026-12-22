#!/usr/bin/env bash
# Usage: deploy.sh <dockerhub user> <image tag>
set -euo pipefail
cd "$(dirname "$0")/.."
kubectl create namespace shop --dry-run=client -o yaml | kubectl apply -f -
kubectl -n shop get secret shop-db >/dev/null 2>&1 ||
  kubectl -n shop create secret generic shop-db --from-literal=password="$(openssl rand -hex 16)"
for f in k8s/app/*.yaml; do
  sed -e "s#REGISTRY_USER#$1#" -e "s#IMAGE_TAG#$2#" "$f" | kubectl apply -f -
done
for d in db products orders web; do kubectl -n shop rollout status deployment/$d --timeout=300s; done
kubectl -n shop get deployments,pods,services,pvc -o wide
curl -fsS "http://$(minikube ip):30080/" | grep -q "Mechanical Keyboard" && echo "Application is reachable"
