#!/usr/bin/env bash
set -Eeuo pipefail

WORKER_IP="${1:?worker IP is required}"
SERVER_IP="${2:?server IP is required}"
CLUSTER_TOKEN="${3:?cluster token is required}"
K3S_VERSION="${4:?K3s version is required}"
NODE_NAME="$(hostname | tr '[:upper:]' '[:lower:]')"
PRIVATE_INTERFACE="$(ip -o -4 address show | awk -v expected="${WORKER_IP}" \
  '{ split($4, address, "/"); if (!found && address[1] == expected) { print $2; found = 1 } }')"
[[ -n "${PRIVATE_INTERFACE}" ]] || {
  echo "No interface has the required worker IP ${WORKER_IP}" >&2
  exit 1
}

for _ in $(seq 1 300); do
  if curl -kfsS --connect-timeout 2 "https://${SERVER_IP}:6443/ping" >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

if ! curl -kfsS --connect-timeout 2 "https://${SERVER_IP}:6443/ping" >/dev/null; then
  echo "K3s server at ${SERVER_IP}:6443 is not reachable" >&2
  exit 1
fi

if ! systemctl is-active --quiet k3s-agent 2>/dev/null || \
  ! systemctl show k3s-agent -p ExecStart --value | grep -Fq -- "--flannel-iface ${PRIVATE_INTERFACE}"; then
  curl -4 --retry 5 --retry-delay 3 --retry-all-errors \
    --connect-timeout 10 --max-time 120 -sfL https://get.k3s.io | env \
    INSTALL_K3S_VERSION="${K3S_VERSION}" \
    INSTALL_K3S_SKIP_SELINUX_RPM=true \
    K3S_URL="https://${SERVER_IP}:6443" \
    K3S_TOKEN="${CLUSTER_TOKEN}" \
    INSTALL_K3S_EXEC="agent --node-name ${NODE_NAME} --node-ip ${WORKER_IP} --flannel-iface ${PRIVATE_INTERFACE}" \
    sh -
fi

for _ in $(seq 1 30); do
  if systemctl is-active --quiet k3s-agent; then
    systemctl --no-pager --full status k3s-agent | sed -n '1,8p'
    exit 0
  fi
  sleep 2
done

echo "K3s agent did not become active in time" >&2
journalctl -u k3s-agent --no-pager -n 100 >&2
exit 1
