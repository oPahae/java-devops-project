#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $EUID == 0 && $(uname -m) == x86_64 ]]
. /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" =~ ^(22|24)\.04$ ]] || { echo "Ubuntu 22.04 ou 24.04 requis"; exit 1; }
awk '/MemTotal/{exit ($2<7000000)}' /proc/meminfo || { echo "Utiliser une machine CI distincte de 8 Gio minimum"; exit 1; }
apt-get update
apt-get install -y ca-certificates curl git openssl
if ! command -v docker >/dev/null; then
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" >/etc/apt/sources.list.d/docker.list
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
systemctl enable --now docker
docker compose version || { echo "Installer Compose v2 adapté à votre Docker existant"; exit 1; }
printf 'vm.max_map_count=%s\nfs.file-max=%s\n' "$(printf '%s\n' 524288 "$(sysctl -n vm.max_map_count)" | sort -rn | head -1)" "$(printf '%s\n' 131072 "$(sysctl -n fs.file-max)" | sort -rn | head -1)" >/etc/sysctl.d/91-sonar-lab.conf
sysctl -p /etc/sysctl.d/91-sonar-lab.conf
umask 077
touch .env
chmod 600 .env
grep -q '^GRAFANA_PASSWORD=' .env || echo "GRAFANA_PASSWORD=$(openssl rand -hex 24)" >>.env
sed -i '/^DOCKER_GID=/d' .env
echo "DOCKER_GID=$(stat -c %g /var/run/docker.sock)" >>.env
docker compose config -q
docker compose up -d --build
docker compose ps
