#!/usr/bin/env bash
# PostgreSQL 17
# Run first: 01
# Usage: bash scripts/05-postgresql.sh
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

postgres_db() {
  yum install -y postgresql17 postgresql17-server
  [ -f /var/lib/pgsql/data/PG_VERSION ] || postgresql-setup --initdb
  # Allow password login on localhost (the default "ident" breaks SonarQube)
  sed -i -E '/^host/ s/(ident|md5)[[:space:]]*$/scram-sha-256/' /var/lib/pgsql/data/pg_hba.conf
  start_service postgresql
}

work=$(mktemp -d /var/tmp/devops.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
postgres_db
echo "DONE: PostgreSQL 17"
