#!/usr/bin/env bash
# =====================================================================
#  DevOps server: one-shot installer for Amazon Linux 2023 (x86_64)
#  Run either way:
#    1) bash install-all.sh
#    2) Select all -> copy -> paste into the EC2 terminal
#  Safe to run again. Log file: /var/log/devops-install.log
# =====================================================================
sudo bash <<'DEVOPS_EOF'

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

# Use the whole EBS volume if it was made bigger after launch, then check its size
prepare_disk() {
  local src disk part size_gb
  src=$(findmnt -no SOURCE /)
  disk=$(lsblk -no PKNAME "$src")
  part=$(cat "/sys/class/block/$(basename "$src")/partition" 2>/dev/null)
  if [ -n "$disk" ] && [ -n "$part" ]; then
    growpart "/dev/$disk" "$part" >/dev/null 2>&1
    xfs_growfs / >/dev/null 2>&1
  fi
  yum clean all >/dev/null 2>&1
  size_gb=$(df -BG --output=size / | tail -1 | tr -dc '0-9')
  if [ "$size_gb" -lt 28 ]; then
    echo "STOP: the root disk is only ${size_gb} GB. This setup needs 30 GB or more (50 GB recommended)."
    echo "AWS console: EC2 > Volumes > select volume > Actions > Modify volume > Size 50"
    echo "Wait one minute, then run this script again."
    return 1
  fi
}

# ---------- 1. Base system ----------
base_tools() {
  yum update -y
  # curl is not listed: AL2023 ships curl-minimal and installing curl conflicts
  yum install -y git wget tar unzip zip jq tree htop make nano openssl \
                 fontconfig dnf-plugins-core python3 python3-pip
  command -v aws || yum install -y awscli-2
}

swap_space() {
  local mem_mb
  mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
  if [ "$mem_mb" -lt 15000 ] && [ -z "$(swapon --show --noheadings)" ]; then
    [ -f /swapfile ] || dd if=/dev/zero of=/swapfile bs=1M count=4096
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  fi
}

# ---------- 2. Java and Maven ----------
java_maven() {
  yum install -y java-21-amazon-corretto-devel
  yum install -y maven
  alternatives --set java  "$JAVA_DIR/bin/java"
  alternatives --set javac "$JAVA_DIR/bin/javac"
  echo "export JAVA_HOME=$JAVA_DIR" > /etc/profile.d/java.sh
}

# ---------- 3. Docker, Compose, Buildx ----------
docker_stack() {
  yum install -y docker
  local dir=/usr/local/lib/docker/cli-plugins
  mkdir -p "$dir"
  fetch "https://github.com/docker/compose/releases/download/$COMPOSE_VER/docker-compose-linux-x86_64" "$dir/docker-compose"
  fetch "https://github.com/docker/buildx/releases/download/$BUILDX_VER/buildx-$BUILDX_VER.linux-amd64" "$dir/docker-buildx"
  chmod 755 "$dir/docker-compose" "$dir/docker-buildx"
  ln -sf "$dir/docker-compose" /usr/local/bin/docker-compose
  start_service docker
  usermod -aG docker "$TARGET_USER"
}

# ---------- 4. Web server and databases ----------
nginx_server() {
  yum install -y nginx
  nginx -t
  start_service nginx
}

postgres_db() {
  yum install -y postgresql17 postgresql17-server
  [ -f /var/lib/pgsql/data/PG_VERSION ] || postgresql-setup --initdb
  # Allow password login on localhost (the default "ident" breaks SonarQube)
  sed -i -E '/^host/ s/(ident|md5)[[:space:]]*$/scram-sha-256/' /var/lib/pgsql/data/pg_hba.conf
  start_service postgresql
}

mariadb_db() {
  yum install -y mariadb114-server || yum install -y mariadb1011-server || yum install -y mariadb105-server
  start_service mariadb
  yum install -y sqlite
}

redis_db() {
  yum install -y redis6
  start_service redis6
}

# ---------- 5. Jenkins ----------
jenkins_server() {
  fetch https://pkg.jenkins.io/rpm-stable/jenkins.repo /etc/yum.repos.d/jenkins.repo
  rpm --import https://pkg.jenkins.io/rpm-stable/jenkins.io-2026.key
  yum install -y jenkins
  getent group docker >/dev/null && usermod -aG docker jenkins
  start_service jenkins
}

# ---------- 6. SonarQube + Scanner ----------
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

sonar_scanner() {
  if [ ! -d /opt/sonar-scanner ]; then
    fetch "https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-$SCANNER_VER.zip" scanner.zip
    unzip -q -o scanner.zip
    mv "sonar-scanner-$SCANNER_VER" /opt/sonar-scanner
  fi
  ln -sf /opt/sonar-scanner/bin/sonar-scanner /usr/local/bin/sonar-scanner
  echo 'sonar.host.url=http://localhost:9000' > /opt/sonar-scanner/conf/sonar-scanner.properties
}

# ---------- 7. Monitoring ----------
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

grafana_server() {
  cat > /etc/yum.repos.d/grafana.repo <<'EOF'
[grafana]
name=grafana
baseurl=https://rpm.grafana.com
repo_gpgcheck=1
enabled=1
gpgcheck=1
gpgkey=https://rpm.grafana.com/gpg.key
sslverify=1
sslcacert=/etc/pki/tls/certs/ca-bundle.crt
EOF
  rpm --import https://rpm.grafana.com/gpg.key
  yum install -y grafana-enterprise
  cat > /etc/grafana/provisioning/datasources/prometheus.yaml <<EOF
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    access: proxy
    url: http://localhost:9090
    isDefault: true
EOF
  chgrp grafana /etc/grafana/provisioning/datasources/prometheus.yaml
  start_service grafana-server
}

# ---------- 8. Cloud and DevOps CLI tools ----------
terraform_ansible() {
  yum config-manager --add-repo https://rpm.releases.hashicorp.com/AmazonLinux/hashicorp.repo
  yum install -y terraform
  yum install -y ansible-core
}

nodejs_runtime() {
  yum install -y nodejs22 nodejs22-npm || yum install -y nodejs npm
}

kubernetes_tools() {
  cat > /etc/yum.repos.d/kubernetes.repo <<EOF
[kubernetes]
name=Kubernetes
baseurl=https://pkgs.k8s.io/core:/stable:/$K8S_MINOR/rpm/
enabled=1
gpgcheck=1
gpgkey=https://pkgs.k8s.io/core:/stable:/$K8S_MINOR/rpm/repodata/repomd.xml.key
EOF
  yum install -y kubectl
  fetch "https://get.helm.sh/helm-$HELM_VER-linux-amd64.tar.gz" helm.tar.gz
  tar xzf helm.tar.gz
  install -m 755 linux-amd64/helm /usr/local/bin/helm
  fetch https://github.com/eksctl-io/eksctl/releases/latest/download/eksctl_Linux_amd64.tar.gz eksctl.tar.gz
  tar xzf eksctl.tar.gz
  install -m 755 eksctl /usr/local/bin/eksctl
}

trivy_scanner() {
  local rpm_file="trivy_${TRIVY_VER}_Linux-64bit.rpm"
  fetch_verified "https://github.com/aquasecurity/trivy/releases/download/v$TRIVY_VER" "$rpm_file" "trivy_${TRIVY_VER}_checksums.txt"
  yum install -y "./$rpm_file"
}

# ---------- Runner ----------
main() {
  grep -q 'Amazon Linux 2023' /etc/os-release 2>/dev/null || { echo "This script needs Amazon Linux 2023."; return 1; }
  [ "$(uname -m)" = "x86_64" ] || { echo "This script needs an x86_64 instance."; return 1; }
  exec > >(tee -a /var/log/devops-install.log) 2>&1
  prepare_disk || return 1

  local ok=() failed=() step work rc
  work=$(mktemp -d /var/tmp/devops.XXXXXX)
  for step in base_tools swap_space java_maven docker_stack nginx_server \
              postgres_db mariadb_db redis_db jenkins_server sonarqube_server \
              sonar_scanner node_exporter_svc prometheus_svc grafana_server \
              terraform_ansible nodejs_runtime kubernetes_tools trivy_scanner; do
    echo; echo "================ $step ================"
    ( set -eo pipefail; cd "$work"; "$step" ) 2>&1 | tee "$work/$step.log"
    rc=${PIPESTATUS[0]}
    if [ "$rc" -eq 0 ]; then ok+=("$step"); else failed+=("$step"); echo "!!! $step FAILED (continuing)"; fi
  done

  echo; echo "================ SERVICE STATUS ================"
  local s
  for s in docker nginx postgresql mariadb redis6 jenkins sonarqube node_exporter prometheus grafana-server; do
    printf '%-16s %s\n' "$s" "$(systemctl is-active "$s" 2>/dev/null)"
  done

  echo; echo "================ VERSIONS ================"
  git --version
  java -version 2>&1 | head -n1
  mvn -v 2>/dev/null | head -n1
  docker --version
  docker compose version
  terraform version | head -n1
  ansible --version | head -n1
  kubectl version --client 2>/dev/null | head -n1
  helm version --short
  node --version
  trivy --version | head -n1

  echo; echo "================ RESULT ================"
  echo "Succeeded: ${#ok[@]}   Failed: ${#failed[@]} ${failed[*]}"
  [ -f /var/lib/jenkins/secrets/initialAdminPassword ] &&
    echo "Jenkins password: $(cat /var/lib/jenkins/secrets/initialAdminPassword)"
  echo "Database password: sudo cat $CRED_FILE"
  echo "Jenkins :8080 | SonarQube :9000 (wait 2-5 min) | Grafana :3000 | Prometheus :9090 | Nginx :80"
  echo "Log out and log in again to use docker without sudo."
  for step in "${failed[@]}"; do
    echo; echo "---- why $step failed ----"; tail -n 6 "$work/$step.log"
  done
  rm -rf "$work"
  df -h /
  [ ${#failed[@]} -eq 0 ]
}

main </dev/null
DEVOPS_EOF
