import http.server
import json
import ssl
import urllib.request
from pathlib import Path

SA = Path("/var/run/secrets/kubernetes.io/serviceaccount")
UNITS = {"n": 1e-9, "u": 1e-6, "m": .001, "Ki": 1024, "Mi": 1048576, "Gi": 1073741824}


def quantity(value):
    for unit, factor in UNITS.items():
        if value.endswith(unit):
            return float(value[:-len(unit)]) * factor
    return float(value)


def read(path):
    request = urllib.request.Request("https://kubernetes.default.svc" + path)
    request.add_header("Authorization", "Bearer " + (SA / "token").read_text().strip())
    with urllib.request.urlopen(request, context=ssl.create_default_context(cafile=str(SA / "ca.crt")), timeout=3) as response:
        return json.load(response)["items"]


def metrics():
    descriptions = {
        "lab_pods": "Application pods in the namespace",
        "lab_restarts_total": "Container restarts in this pod",
        "lab_ready": "Pod readiness condition",
        "lab_scrape": "Actuator scrape succeeded",
        "lab_cpu_cores": "CPU cores used by the pod",
        "lab_memory_bytes": "Pod memory working set in bytes",
        "lab_metrics_server": "Metrics Server query succeeded",
        "jvm_memory_used_bytes": "Memory used in each JVM pool in bytes",
        "jvm_threads_live_threads": "Number of live JVM threads",
        "http_server_requests_seconds": "HTTP request duration in seconds",
    }
    for metric, help_text in descriptions.items():
        kind = "counter" if metric.endswith("_total") else "gauge"
        if metric == "http_server_requests_seconds":
            kind = "histogram"
        yield f"# HELP {metric} {help_text}"
        yield f"# TYPE {metric} {kind}"
    pods = read("/api/v1/namespaces/devops/pods?labelSelector=app%3Djava-devops")
    yield f"lab_pods {len(pods)}"
    names = set()
    for pod in pods:
        name = pod["metadata"]["name"]
        names.add(name)
        status = pod["status"]
        label = 'pod="' + name + '"'
        containers = status.get("containerStatuses", [])
        yield 'lab_restarts_total{' + label + '} ' + str(sum(c["restartCount"] for c in containers))
        ready = any(c["type"] == "Ready" and c["status"] == "True" for c in status.get("conditions", []))
        yield 'lab_ready{' + label + '} ' + str(int(ready))
        if ready:
            try:
                with urllib.request.urlopen("http://" + status["podIP"] + ":8080/actuator/prometheus", timeout=2) as res:
                    for line in res.read().decode().splitlines():
                        if line.startswith(("jvm_memory_used_bytes{", "jvm_threads_live_threads ",
                                            "jvm_threads_live_threads{", "http_server_requests_seconds_bucket{",
                                            "http_server_requests_seconds_count{", "http_server_requests_seconds_sum{")):
                            key, value = line.split(" ", 1)
                            key = key.replace("{", "{" + label + ",", 1) if "{" in key else key + "{" + label + "}"
                            yield key + " " + value
                yield "lab_scrape{" + label + "} 1"
            except OSError:
                yield "lab_scrape{" + label + "} 0"
    try:
        for pod in read("/apis/metrics.k8s.io/v1beta1/namespaces/devops/pods"):
            name = pod["metadata"]["name"]
            if name in names:
                for resource, metric in [("cpu", "lab_cpu_cores"), ("memory", "lab_memory_bytes")]:
                    total = sum(quantity(c["usage"][resource]) for c in pod["containers"])
                    yield f'{metric}{{pod="{name}"}} {total}'
        yield "lab_metrics_server 1"
    except OSError:
        yield "lab_metrics_server 0"


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/metrics":
            return self.send_error(404)
        try:
            data = ("\n".join(metrics()) + "\n").encode()
        except OSError:
            return self.send_error(503)
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    http.server.HTTPServer(("0.0.0.0", 9100), Handler).serve_forever()
