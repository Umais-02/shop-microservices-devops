#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../k8s/monitoring"
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1 ||
  kubectl -n monitoring create secret generic grafana-admin --from-literal=password="$(openssl rand -hex 16)"
kubectl -n monitoring create configmap prometheus-config --from-file=prometheus.yml --dry-run=client -o yaml | kubectl apply -f -
kubectl -n monitoring create configmap grafana-dashboards --from-file=dashboard.json --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f stack.yaml
for d in kube-state-metrics prometheus grafana; do kubectl -n monitoring rollout status deployment/$d --timeout=300s; done
kubectl -n monitoring get pods,services
