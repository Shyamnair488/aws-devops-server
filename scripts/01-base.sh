#!/usr/bin/env bash
# Base tools, disk check, swap
# Run first: none
# Usage: bash scripts/01-base.sh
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

work=$(mktemp -d /var/tmp/devops.XXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
prepare_disk || exit 1
base_tools
swap_space
echo "DONE: Base tools, disk check, swap"
