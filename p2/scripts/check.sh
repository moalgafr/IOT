#!/usr/bin/env bash
# Verify Part 2 from the machine running Vagrant: VM, K3s, apps, and routing.
set -Eeuo pipefail

TEAM_LOGIN="${IOT_LOGIN-moalgafr}"
[[ "${TEAM_LOGIN}" =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,61}$ ]] || {
  echo "IOT_LOGIN must contain letters, digits or hyphens" >&2
  exit 1
}
SERVER_NAME="${TEAM_LOGIN}S"
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

read -r -d '' REMOTE_CHECK <<REMOTE || true
set -eu
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
k() { /usr/local/bin/kubectl "\$@"; }
fail() { echo "FAIL: \$*" >&2; exit 1; }

[ "\$(hostname)" = "${SERVER_NAME}" ] || fail "hostname is \$(hostname)"
ip -o -4 address show | grep -q ' 192\.168\.56\.110/' || fail "missing 192.168.56.110"
systemctl is-active --quiet k3s || fail "k3s server is not active"
echo "OK: ${SERVER_NAME} at 192.168.56.110 runs the K3s server"

k get nodes -o wide
[ "\$(k get nodes -o name | wc -l)" -eq 1 ] || fail "expected exactly one node"

ready() { k get deployment "\$1" -o jsonpath='{.status.readyReplicas}'; }
[ "\$(ready app-one)" = 1 ] || fail "app-one is not 1/1"
[ "\$(ready app-two)" = 3 ] || fail "app-two is not 3/3"
[ "\$(ready app-three)" = 1 ] || fail "app-three is not 1/1"
echo "OK: app-one 1/1, app-two 3/3, app-three 1/1"

route() {
  host="\$1"; expected="\$2"
  body=\$(curl -fsS --max-time 10 -H "Host: \${host}" http://192.168.56.110/)
  echo "\${body}" | grep -q "Hello from \${expected}\." ||
    fail "Host '\${host}' did not reach \${expected}"
  echo "OK: Host '\${host}' -> \${expected}"
}
route app1.com app1
route app2.com app2
route app3.com app3
route anything.example app3
body=\$(curl -fsS --max-time 10 http://192.168.56.110/)
echo "\${body}" | grep -q "Hello from app3\." || fail "bare IP did not reach app3"
echo "OK: bare IP 192.168.56.110 -> app3"

# Requests to app2.com must be spread over its three replicas.
pods=\$(for _ in \$(seq 1 30); do
  curl -fsS --max-time 10 -H 'Host: app2.com' http://192.168.56.110/ |
    grep -o 'app-two-[a-z0-9]*-[a-z0-9]*' | head -n1
done | sort -u | wc -l)
[ "\${pods}" -ge 2 ] || fail "app2.com traffic reached only \${pods} pod"
echo "OK: app2.com traffic served by \${pods} distinct replicas"

k get all
k get ingress
REMOTE

vagrant ssh "${SERVER_NAME}" -c "${REMOTE_CHECK}"
echo "Part 2 checks passed."
