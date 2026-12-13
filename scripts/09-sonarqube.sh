#!/usr/bin/env bash
# SonarQube
# Run first: 01, 02, 05
# Usage: bash scripts/09-sonarqube.sh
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

sonarqube_server() {
  id sonar &>/dev/null || useradd --system --create-home --shell /bin/bash sonar

  local pass
  if [ -f /opt/sonarqube/conf/sonar.properties ] && grep -q '^sonar.jdbc.password=' /opt/sonarqube/conf/sonar.properties; then
    pass=$(sed -n 's/^sonar.jdbc.password=//p' /opt/sonarqube/conf/sonar.properties | tail -1)
  else
    pass=$(openssl rand -hex 16)
  fi

  cd /tmp   # the postgres user must be able to read the current folder
  runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='sonar'" | grep -q 1 ||
    runuser -u postgres -- psql -v ON_ERROR_STOP=1 -c "CREATE ROLE sonar LOGIN"
  echo "ALTER ROLE sonar WITH PASSWORD '$pass';" | runuser -u postgres -- psql -v ON_ERROR_STOP=1
  runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='sonarqube'" | grep -q 1 ||
    runuser -u postgres -- createdb -O sonar -E UTF8 -T template0 sonarqube
  cd "$OLDPWD"   # back to the disk-backed work folder for big downloads

  if [ ! -d /opt/sonarqube ]; then
    fetch "https://binaries.sonarsource.com/Distribution/sonarqube/sonarqube-$SONAR_VER.zip" sonarqube.zip
    unzip -q -o sonarqube.zip
    mv "sonarqube-$SONAR_VER" /opt/sonarqube
  fi

  local conf=/opt/sonarqube/conf/sonar.properties
  sed -i '/^sonar\.jdbc\./d' "$conf"
  cat >> "$conf" <<EOF
sonar.jdbc.username=sonar
sonar.jdbc.password=$pass
sonar.jdbc.url=jdbc:postgresql://localhost/sonarqube
EOF
  chmod 640 "$conf"
  chown -R sonar:sonar /opt/sonarqube
  echo "PostgreSQL  db=sonarqube user=sonar password=$pass" > "$CRED_FILE"
  chmod 600 "$CRED_FILE"

  cat > /etc/sysctl.d/99-sonarqube.conf <<EOF
vm.max_map_count=524288
fs.file-max=131072
EOF
  sysctl --system >/dev/null

  cat > /etc/systemd/system/sonarqube.service <<EOF
[Unit]
Description=SonarQube
After=network.target postgresql.service
Wants=postgresql.service

[Service]
Type=forking
User=sonar
Group=sonar
Environment=SONAR_JAVA_PATH=$JAVA_DIR/bin/java
ExecStart=/opt/sonarqube/bin/linux-x86-64/sonar.sh start
ExecStop=/opt/sonarqube/bin/linux-x86-64/sonar.sh stop
LimitNOFILE=131072
LimitNPROC=8192
TimeoutStartSec=300
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
  start_service sonarqube
}

work=$(mktemp -d /var/tmp/devops.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
sonarqube_server
echo "DONE: SonarQube"
