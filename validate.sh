#!/usr/bin/env bash
# Checks that every tool is installed and every service answers.
# Usage: bash validate.sh
[ "$(id -u)" -eq 0 ] || exec sudo bash "$0" "$@"
export PATH="$PATH:/usr/local/bin"
pass=0; fail=0
check() { # "label" "command"
  if bash -c "set -o pipefail; $2" >/dev/null 2>&1; then
    printf '  PASS  %s\n' "$1"; pass=$((pass+1))
  else
    printf '  FAIL  %s\n' "$1"; fail=$((fail+1))
  fi
}

echo "== Tools"
for c in git java javac mvn docker nginx psql mariadb sqlite3 redis6-cli node terraform ansible kubectl helm eksctl trivy aws sonar-scanner prometheus node_exporter; do
  check "$c" "command -v $c"
done
check "docker compose" "docker compose version"
check "docker buildx"  "docker buildx version"

echo "== Services"
for s in docker nginx postgresql mariadb redis6 jenkins sonarqube node_exporter prometheus grafana-server; do
  check "$s is running" "systemctl is-active --quiet $s"
done

echo "== Databases"
check "PostgreSQL query" "cd /tmp && runuser -u postgres -- psql -tAc 'select 1'"
check "MariaDB query"    "mariadb -e 'select 1'"
check "Redis ping"       "redis6-cli ping | grep -q PONG"

echo "== Web endpoints"
check "Nginx :80"           "curl -fsS http://localhost/"
check "Jenkins :8080"       "curl -fsS http://localhost:8080/login"
check "SonarQube is UP"     "curl -fsS http://localhost:9000/api/system/status | grep '\"status\":\"UP\"'"
check "Grafana :3000"       "curl -fsS http://localhost:3000/api/health"
check "Prometheus :9090"    "curl -fsS http://localhost:9090/-/healthy"
check "Node Exporter :9100" "curl -fsS http://localhost:9100/metrics | grep '^node_cpu_seconds_total'"
check "Prometheus is scraping Node Exporter" \
  "curl -fsS 'http://localhost:9090/api/v1/query?query=up%7Bjob%3D%22node_exporter%22%7D' | grep '\"1\"\\]'"

echo
echo "Passed: $pass   Failed: $fail"
echo "SonarQube can take 5 minutes to start. Run this again if only SonarQube failed."
[ "$fail" -eq 0 ]
