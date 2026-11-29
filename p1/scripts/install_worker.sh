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

# No deadline: a slow machine only takes longer. Progress is printed every
# 30 s so a step that never finishes is visible instead of silent.
wait_until() {
  local what="$1" start="${SECONDS}" next=30
  shift
  until "$@"; do
    if (( SECONDS - start >= next )); then
      echo "Still waiting for ${what} ($(( SECONDS - start ))s)..."
      next=$(( next + 30 ))
    fi
    sleep 2
  done
}

# Fetch the K3s installer. A stalled transfer (under 1 KB/s for 60 s) is
# retried; there is no cap on total download time.
fetch_installer() {
  until curl -4 -sfL --connect-timeout 30 --speed-limit 1024 --speed-time 60 \
      https://get.k3s.io -o "$1"; do
    echo "Downloading the K3s installer failed; retrying in 5 s..."
    sleep 5
  done
}

server_reachable() {
  curl -kfsS --connect-timeout 2 "https://${SERVER_IP}:6443/ping" >/dev/null 2>&1
}
wait_until "the K3s server at ${SERVER_IP}:6443" server_reachable

if ! systemctl is-active --quiet k3s-agent 2>/dev/null || \
  ! systemctl show k3s-agent -p ExecStart --value | grep -Fq -- "--flannel-iface ${PRIVATE_INTERFACE}"; then
  INSTALLER="$(mktemp)"
  fetch_installer "${INSTALLER}"
  env \
    INSTALL_K3S_VERSION="${K3S_VERSION}" \
    INSTALL_K3S_SKIP_SELINUX_RPM=true \
    K3S_URL="https://${SERVER_IP}:6443" \
    K3S_TOKEN="${CLUSTER_TOKEN}" \
    INSTALL_K3S_EXEC="agent --node-name ${NODE_NAME} --node-ip ${WORKER_IP} --flannel-iface ${PRIVATE_INTERFACE}" \
    sh "${INSTALLER}"
  rm -f -- "${INSTALLER}"
fi

agent_active() { systemctl is-active --quiet k3s-agent; }
wait_until "the k3s-agent service to be active" agent_active
systemctl --no-pager --full status k3s-agent | sed -n '1,8p'
