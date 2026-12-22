#!/usr/bin/env bash
# Same heavy load is measured before and after scaling, so the two are comparable.
set -euo pipefail
mkdir -p evidence
T=(60 90 150 90); [ -z "${QUICK:-}" ] || T=(15 20 75 20)   # seconds per phase
HOST="http://$(minikube ip):30080"
run() { # name users seconds
  echo "== $1: $2 users for $3 s =="
  docker run --rm --network host -v "$PWD/load:/load:ro" locustio/locust:2.32.4 -f /load/locustfile.py --headless \
    --host "$HOST" -u "$2" -r 20 -t "${3}s" --only-summary --exit-code-on-error 0 >"$OUT" 2>&1 || true
  grep -E 'Name|browse|order|Aggregated|percentiles' "$OUT" | tee "evidence/load-$1.txt"
  kubectl -n shop get deployment web products | tee -a "evidence/load-$1.txt"
}
sample() {
  echo "time,web_replicas,products_replicas,web_cpu_percent,products_cpu_percent"
  while :; do
    r() { kubectl -n shop get deploy "$1" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true; }
    c() { kubectl -n shop get hpa "$1" -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' 2>/dev/null || true; }
    echo "$(date +%T),$(r web),$(r products),$(c web),$(c products)"; sleep 5
  done
}
OUT=$(mktemp)
sample > evidence/scaling.csv & S=$!; trap 'kill $S 2>/dev/null || true' EXIT
run normal 10 ${T[0]}
run high-before-scaling 80 ${T[1]}
kubectl apply -f k8s/hpa.yaml
run ramp-with-hpa 80 ${T[2]}
kubectl -n shop get hpa | tee evidence/hpa.txt
run high-after-scaling 80 ${T[3]}
kubectl -n shop get hpa | tee -a evidence/hpa.txt
kubectl -n shop get events --field-selector involvedObject.kind=HorizontalPodAutoscaler --sort-by=.lastTimestamp | tee evidence/hpa-events.txt
kubectl -n shop get pods | tee evidence/pods-scaled.txt
kubectl top pods -n shop | tee evidence/top.txt || true
