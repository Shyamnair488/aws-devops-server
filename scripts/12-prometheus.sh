#!/usr/bin/env bash
# Prometheus
# Run first: 01
# Usage: bash scripts/12-prometheus.sh
[ "$(id -u)" -eq 0 ] || exec sudo bash "$0" "$@"
set -eo pipefail
export PATH="$PATH:/usr/local/bin"

# ---------- Versions (change here to upgrade) ----------
COMPOSE_VER=v5.8.1
BUILDX_VER=v0.39.1
PROM_VER=3.16.0
NODE_EXP_VER=1.10.2
SONAR_VER=26.12.0.136340
SCANNER_VER=8.1.0.6389
K8S_MINOR=v1.36
HELM_VER=v4.3.3
TRIVY_VER=0.77.0

JAVA_DIR=/usr/lib/jvm/java-21-amazon-corretto.x86_64
CRED_FILE=/root/devops-credentials.txt
TARGET_USER="${SUDO_USER:-ec2-user}"
[ "$TARGET_USER" = root ] && TARGET_USER=ec2-user   # boot (user data) runs as root

fetch() { curl -fsSL --retry 3 --retry-delay 5 -o "$2" "$1"; }

# Download a GitHub release file and check it against the published checksums
fetch_verified() { # base_url file checksum_file
  fetch "$1/$2" "$2"
  fetch "$1/$3" sums.txt
  grep " $2\$" sums.txt | sha256sum -c -
}

add_user() { id "$1" &>/dev/null || useradd --system --no-create-home --shell /bin/false "$1"; }

start_service() { systemctl daemon-reload; systemctl enable "$1"; systemctl restart "$1"; }

prometheus_svc() {
  local name="prometheus-$PROM_VER.linux-amd64"
  fetch_verified "https://github.com/prometheus/prometheus/releases/download/v$PROM_VER" "$name.tar.gz" sha256sums.txt
  tar xzf "$name.tar.gz"
  systemctl stop prometheus 2>/dev/null || true
  install -m 755 "$name/prometheus" "$name/promtool" /usr/local/bin/
  add_user prometheus
  mkdir -p /etc/prometheus /var/lib/prometheus
  [ -f /etc/prometheus/prometheus.yml ] && cp /etc/prometheus/prometheus.yml /etc/prometheus/prometheus.yml.bak
  cat > /etc/prometheus/prometheus.yml <<EOF
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: prometheus
    static_configs:
      - targets: ["localhost:9090"]
  - job_name: node_exporter
    static_configs:
      - targets: ["localhost:9100"]
EOF
  promtool check config /etc/prometheus/prometheus.yml
  chown -R prometheus:prometheus /etc/prometheus /var/lib/prometheus
  # Console templates are not shipped in Prometheus 3.x, so no --web.console.* flags
  cat > /etc/systemd/system/prometheus.service <<EOF
[Unit]
Description=Prometheus
Wants=network-online.target
After=network-online.target

[Service]
User=prometheus
Group=prometheus
ExecStart=/usr/local/bin/prometheus --config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/var/lib/prometheus
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
  start_service prometheus
}

work=$(mktemp -d /var/tmp/devops.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
prometheus_svc
echo "DONE: Prometheus"
