#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $EUID == 0 && $(uname -m) == x86_64 && $(nproc) -ge 2 ]]
[[ ${1:-} =~ ^[a-z0-9][a-z0-9_-]*/java-devops$ && -f ${2:-} ]] || { echo "Usage: sudo bash scripts/ec2.sh compte/java-devops /chemin/ci.pub"; exit 2; }
. /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" =~ ^(22|24)\.04$ ]] || { echo "Ubuntu 22.04 ou 24.04 requis"; exit 1; }
ssh-keygen -lf "$2"
awk '/MemTotal/{exit ($2<1750000)}' /proc/meminfo
df -Pk / | awk 'NR==2{exit ($4<5242880)}'
apt-get update
apt-get install -y ca-certificates curl openssl
if ! command -v k3s >/dev/null; then
  curl -fsSL https://get.k3s.io -o /root/install-k3s.sh
  INSTALL_K3S_CHANNEL=stable sh /root/install-k3s.sh server --disable traefik --disable servicelb --disable local-storage --write-kubeconfig-mode 600
fi
systemctl is-active k3s
k() { k3s kubectl "$@"; }
for _ in {1..60}; do
  if k get nodes -o name 2>/dev/null | grep -q node; then break; fi
  sleep 2
done
k wait node --all --for=condition=Ready --timeout=180s
k apply -f kubernetes/namespace.yaml
if ! k -n devops get secret upload >/dev/null 2>&1; then
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT
  openssl rand -hex 32 | tr -d '\n' >"$tmp"
  k -n devops create secret generic upload --from-file=token="$tmp"
fi
install -d -m 700 /etc/java-devops
install -m 600 kubernetes/app.yaml /etc/java-devops/
echo "$1" >/etc/java-devops/repository
install -m 755 scripts/deploy.sh /usr/local/bin/lab-deploy
if ! id labci >/dev/null 2>&1; then
  useradd -m -s /bin/bash labci
fi
echo 'labci ALL=(root) NOPASSWD: /usr/local/bin/lab-deploy' >/etc/sudoers.d/labci
chmod 440 /etc/sudoers.d/labci
visudo -cf /etc/sudoers.d/labci
install -d -m 700 -o labci -g labci /home/labci/.ssh
key=$(awk 'NR==1 && $1=="ssh-ed25519"{print $1" "$2}' "$2")
test -n "$key"
touch /home/labci/.ssh/authorized_keys
chmod 600 /home/labci/.ssh/authorized_keys
if ! grep -Fq "$key" /home/labci/.ssh/authorized_keys; then
  printf '\nrestrict,command="sudo /usr/local/bin/lab-deploy \\"$SSH_ORIGINAL_COMMAND\\"" %s\n' "$key" >>/home/labci/.ssh/authorized_keys
fi
chown labci:labci /home/labci/.ssh/authorized_keys
k -n devops create configmap collector --from-file=monitoring/collector.py --dry-run=client -o yaml | k apply -f -
k apply -f kubernetes/metrics.yaml
k -n devops rollout restart deployment/collector
k -n devops rollout status deployment/collector --timeout=150s
k -n devops get svc collector
free -h
