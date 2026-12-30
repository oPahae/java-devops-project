#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -f target/app.jar
tmp=$(mktemp -d)
export LAB_UPLOAD_TOKEN
LAB_UPLOAD_TOKEN=$(openssl rand -hex 32)
export JAVA_TOOL_OPTIONS
JAVA_TOOL_OPTIONS=$(cut -d '"' -f2 < <(grep '^ENV JAVA_TOOL_OPTIONS' docker/Dockerfile))
java -jar target/app.jar --server.address=127.0.0.1 --server.port=18080 >"$tmp/output" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
base=http://127.0.0.1:18080
for _ in {1..120}; do
  if ! kill -0 "$pid"; then cat "$tmp/output"; exit 1; fi
  if curl -fsS "$base/actuator/health/readiness" 2>/dev/null | grep -q UP; then break; fi
  sleep 1
done
curl -fsS "$base/api/quote?code=JAVA&quantity=10" | grep -F '"totalCentimes":108000'
truncate -s 1024 "$tmp/file"
printf 'X-Upload-Token: %s\n' "$LAB_UPLOAD_TOKEN" | curl -fsS -H @- -F "file=@$tmp/file" "$base/api/upload" | grep -F '"bytes":1024'
truncate -s 2300K "$tmp/file"
code=$(printf 'X-Upload-Token: %s\n' "$LAB_UPLOAD_TOKEN" | curl -sS -H @- -o /dev/null -w '%{http_code}' -F "file=@$tmp/file" "$base/api/upload")
echo "Upload 2300 Kio HTTP $code"
test "$code" = 413
curl -fsS "$base/actuator/prometheus" >"$tmp/metrics"
grep -m1 '^http_server_requests_seconds_bucket' "$tmp/metrics"
grep -m1 '^jvm_memory_used_bytes' "$tmp/metrics"
