#!/usr/bin/env bash
set -euo pipefail
host=ubuntu@16.192.187.149
opts=(-o StrictHostKeyChecking=yes -o IdentitiesOnly=yes -i "${1:?Chemin de la clé EC2}")
ip() {
  ssh "${opts[@]}" "$host" "sudo k3s kubectl -n devops get service $1 -o jsonpath='{.spec.clusterIP}'"
}
collector=$(ip collector)
app=$(ip java-devops)
[[ "$collector" =~ ^[0-9.]+$ && "$app" =~ ^[0-9.]+$ ]]
exec ssh "${opts[@]}" -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -N -L "127.0.0.1:19100:$collector:9100" -L "127.0.0.1:18080:$app:8080" "$host"
