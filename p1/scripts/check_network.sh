#!/usr/bin/env bash
# Optional cross-node overlay test; removes only its own temporary namespace.
set -Eeuo pipefail

TEAM_LOGIN="${IOT_LOGIN-moalgafr}"
if [[ ! "${TEAM_LOGIN}" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || \
  (( ${#TEAM_LOGIN} > 61 )); then
  echo "IOT_LOGIN must contain 1-61 letters, digits or hyphens and start with a letter or digit" >&2
  exit 1
fi
SERVER_NAME="${TEAM_LOGIN}S"
SERVER_NODE="${TEAM_LOGIN,,}s"
WORKER_NODE="${TEAM_LOGIN,,}sw"
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
command -v vagrant >/dev/null || { echo "Vagrant is not installed or not in PATH" >&2; exit 1; }

read -r -d '' NETWORK_CHECK <<EOF || true
set -eu
kubectl() { sudo /usr/local/bin/kubectl "\$@"; }
namespace=''
cleanup() {
  status=\$?
  if [ -n "\${namespace}" ]; then
    if ! kubectl delete namespace "\${namespace}" --wait=true --timeout=60s; then
      echo "Cleanup failed: inspect temporary namespace \${namespace}" >&2
      status=1
    fi
  fi
  exit "\${status}"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
kubectl wait --for=condition=Ready 'node/${SERVER_NODE}' 'node/${WORKER_NODE}' --timeout=120s

# The API assigns a fresh name; create cannot overwrite an existing namespace.
namespace=\$(kubectl create -f - -o 'jsonpath={.metadata.name}' <<'NAMESPACE'
apiVersion: v1
kind: Namespace
metadata:
  generateName: iot-p1-network-
NAMESPACE
)
[ -n "\${namespace}" ] || { echo 'Namespace creation returned no name' >&2; exit 1; }
printf 'Temporary network-test namespace: %s\\n' "\${namespace}"
kubectl -n "\${namespace}" wait --for=create serviceaccount/default --timeout=30s
for mapping in 'server-probe:${SERVER_NODE}' 'worker-probe:${WORKER_NODE}'; do
  pod_name=\${mapping%%:*}
  node_name=\${mapping#*:}
  kubectl -n "\${namespace}" create -f - <<POD
apiVersion: v1
kind: Pod
metadata:
  name: \${pod_name}
spec:
  nodeName: \${node_name}
  restartPolicy: Never
  automountServiceAccountToken: false
  containers:
    - name: probe
      image: docker.io/library/busybox:1.37.0
      command: ["sh", "-c", "sleep 600"]
      resources:
        requests: {cpu: 10m, memory: 8Mi}
        limits: {cpu: 100m, memory: 32Mi}
POD
done
kubectl -n "\${namespace}" wait --for=condition=Ready \
  pod/server-probe pod/worker-probe --timeout=180s
server_ip=\$(kubectl -n "\${namespace}" get pod server-probe -o 'jsonpath={.status.podIP}')
worker_ip=\$(kubectl -n "\${namespace}" get pod worker-probe -o 'jsonpath={.status.podIP}')
if [ -z "\${server_ip}" ] || [ -z "\${worker_ip}" ] || [ "\${server_ip}" = "\${worker_ip}" ]; then
  echo 'Expected two distinct pod IPs' >&2
  exit 1
fi
printf 'Server pod: %s; worker pod: %s\\n' "\${server_ip}" "\${worker_ip}"
kubectl -n "\${namespace}" exec server-probe -- ping -c 2 -W 3 "\${worker_ip}"
kubectl -n "\${namespace}" exec worker-probe -- ping -c 2 -W 3 "\${server_ip}"
EOF

vagrant ssh "${SERVER_NAME}" -c "${NETWORK_CHECK}"
echo "Cross-node network verification passed; temporary namespace removed."
