# Shop microservices

Three Flask services (`web` → `orders` → `products`) with PostgreSQL, delivered by Jenkins to Minikube
and monitored with Prometheus and Grafana.

| Path | Contents |
|---|---|
| `services/` | Application code, unit tests, Dockerfiles |
| `functional-tests/` | Selenium tests |
| `load/` | Locust workload |
| `k8s/` | Kubernetes, HPA and monitoring files |
| `scripts/setup-server.sh` | Installs Docker, Jenkins and Minikube on Ubuntu 24.04 |
| `scripts/add-credentials.sh` | Stores your DockerHub token in Jenkins (run it yourself) |
| `Jenkinsfile` | The pipeline |
