#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
k() { k3s kubectl -n devops "$@"; }
room() {
  awk '/MemAvailable/{exit ($2<550000)}' /proc/meminfo || { echo "Moins de 550000 Kio disponibles, démonstration annulée"; exit 1; }
  [[ $(k get deploy java-devops -o jsonpath='{.spec.replicas}') == 1 ]]
}
case ${1:-} in
  scale)
    room
    k top pods
    k apply -f kubernetes/hpa.yaml
    ;;
  reset)
    k delete hpa java-devops --ignore-not-found
    k scale deployment/java-devops --replicas=1
    k rollout status deploy/java-devops
    ;;
  heal)
    pod=$(k get pods -l app=java-devops -o jsonpath='{.items[0].metadata.name}')
    k get pod "$pod"
    cid=$(k get pod "$pod" -o jsonpath='{.status.containerStatuses[0].containerID}')
    [[ $cid =~ ^containerd://[a-f0-9]{64}$ ]]
    k3s crictl stop --timeout 2 "${cid#containerd://}"
    for _ in {1..60}; do
      new=$(k get pod "$pod" -o jsonpath='{.status.containerStatuses[0].containerID}')
      if [[ -n "$new" && "$new" != "$cid" ]]; then
        k wait --for=condition=Ready "pod/$pod" --timeout=240s
        k get pod "$pod"
        exit 0
      fi
      sleep 2
    done
    exit 1
    ;;
  oom)
    room
    if k get hpa java-devops >/dev/null 2>&1; then exit 1; fi
    image=$(k get deploy java-devops -o jsonpath='{.spec.template.spec.containers[0].image}')
    sed "s|IMAGE_REF|$image|" kubernetes/oom.yaml | k create -f -
    tmp=$(mktemp)
    trap 'if [[ -n ${pid:-} ]]; then kill "$pid" 2>/dev/null || true; fi; rm -f "$tmp"; k delete pod upload-lab --ignore-not-found --wait=false' EXIT
    k wait --for=condition=Ready pod/upload-lab --timeout=100s
    for _ in {1..70}; do
      if k logs upload-lab 2>/dev/null | grep 'Started Application' >/dev/null; then break; fi
      sleep 2
    done
    k port-forward pod/upload-lab 18081:8080 &
    pid=$!
    ready=no
    for _ in {1..90}; do
      kill -0 "$pid"
      if curl -fsS --max-time 3 http://127.0.0.1:18081/actuator/health/readiness 2>/dev/null; then ready=yes; break; fi
      sleep 2
    done
    [[ $ready == yes ]]
    token=$(k get secret upload -o jsonpath='{.data.token}' | base64 -d)
    truncate -s 350M "$tmp"
    printf 'X-Upload-Token: %s\n' "$token" | curl --max-time 50 -H @- -F "file=@$tmp" http://127.0.0.1:18081/api/upload || true
    for _ in {1..20}; do
      reason=$(k get pod upload-lab -o jsonpath='{.status.containerStatuses[0].state.terminated.reason}')
      if [[ "$reason" == OOMKilled ]]; then echo "$reason"; exit 0; fi
      sleep 1
    done
    k describe pod upload-lab
    exit 1
    ;;
  *) echo "scale | reset | heal | oom"; exit 2 ;;
esac
