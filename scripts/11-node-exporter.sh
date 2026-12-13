#!/usr/bin/env bash
# Node Exporter
# Run first: 01
# Usage: bash scripts/11-node-exporter.sh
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

node_exporter_svc() {
  local name="node_exporter-$NODE_EXP_VER.linux-amd64"
  fetch_verified "https://github.com/prometheus/node_exporter/releases/download/v$NODE_EXP_VER" "$name.tar.gz" sha256sums.txt
  tar xzf "$name.tar.gz"
  systemctl stop node_exporter 2>/dev/null || true
  install -m 755 "$name/node_exporter" /usr/local/bin/
  add_user node_exporter
  cat > /etc/systemd/system/node_exporter.service <<EOF
[Unit]
Description=Node Exporter
After=network.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
  start_service node_exporter
}

work=$(mktemp -d /var/tmp/devops.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
node_exporter_svc
echo "DONE: Node Exporter"
