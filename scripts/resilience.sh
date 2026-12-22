#!/usr/bin/env bash
# Usage: resilience.sh <dockerhub user> <new tag>
# Kills a pod, then rolls out a new version, while polling the site throughout.
set -euo pipefail
mkdir -p evidence
URL="http://$(minikube ip):30080/"
poll() { while :; do echo "$(date +%T) $(curl -s -o /dev/null -m 5 -w '%{http_code}' "$URL" || true)"; sleep 0.25; done > "$1"; }
summary() { awk -v n="$2" '{t++; if ($2=="200") ok++} END {printf "%s: %d of %d requests succeeded\n", n, ok, t}' "$1"; }

{
  echo "== Fault recovery =="
  kubectl -n shop get pods -l app=web
  poll evidence/recovery-poll.txt & P=$!; trap 'kill $P 2>/dev/null || true' EXIT
  sleep 3
  victim=$(kubectl -n shop get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
  start=$(date +%s)
  kubectl -n shop delete pod "$victim" --grace-period=0 --force 2>&1
  kubectl -n shop get pods -l app=web
  kubectl -n shop rollout status deployment/web --timeout=120s
  echo "Replacement ready after $(( $(date +%s) - start )) s"
  kubectl -n shop get pods -l app=web
  sleep 3; kill $P; wait $P 2>/dev/null || true
  summary evidence/recovery-poll.txt "During pod failure"
} | tee evidence/recovery.txt

{
  echo "== Rolling update =="
  echo "Before: $(curl -s "${URL}health")"
  poll evidence/rolling-poll.txt & P=$!; trap 'kill $P 2>/dev/null || true' EXIT
  kubectl -n shop set image deployment/web web="$1/shop-web:$2"
  kubectl -n shop rollout status deployment/web --timeout=180s
  sleep 3; kill $P; wait $P 2>/dev/null || true
  echo "After:  $(curl -s "${URL}health")"
  kubectl -n shop rollout history deployment/web
  summary evidence/rolling-poll.txt "During rolling update"
} | tee evidence/rolling.txt
