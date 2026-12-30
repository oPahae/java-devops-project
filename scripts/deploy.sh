#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/local/bin:/usr/bin:/bin
cd /etc/java-devops
repo=$(cat repository)
ref=${1:-${SSH_ORIGINAL_COMMAND:-}}
[[ "$ref" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 2
exec 9>/run/java-devops.lock
flock -n 9
k() { k3s kubectl -n devops "$@"; }
if k get hpa java-devops >/dev/null 2>&1; then
  echo "Désactiver le HPA avec demo.sh reset avant livraison"
  exit 1
fi
if k get deploy java-devops >/dev/null 2>&1; then
  [[ $(k get deploy java-devops -o jsonpath='{.spec.replicas}') == 1 ]] || { echo "Revenir au profil un pod avant livraison"; exit 1; }
  awk '/MemAvailable/{exit ($2<512000)}' /proc/meminfo || { echo "Mémoire insuffisante pour le rollout"; exit 1; }
fi
sed "s|IMAGE_REF|$repo@$ref|g" app.yaml | k apply -f -
k rollout status deployment/java-devops --timeout=330s
test "$(k get deploy java-devops -o jsonpath='{.spec.template.spec.containers[0].image}')" = "$repo@$ref"
ip=$(k get svc java-devops -o jsonpath='{.spec.clusterIP}')
curl -fsS --retry 4 --retry-connrefused --max-time 8 "http://$ip:8080/actuator/health/readiness" | grep -F '"UP"'
curl -fsS --max-time 8 "http://$ip:8080/api/quote?code=JAVA&quantity=10" | grep -F '"totalCentimes":108000'
