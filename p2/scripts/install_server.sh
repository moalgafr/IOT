#!/usr/bin/env bash
# Install K3s in server mode with its bundled Traefik ingress controller.
set -Eeuo pipefail

SERVER_IP="${1:?server IP is required}"
K3S_VERSION="${2:?K3s version is required}"
NODE_NAME="$(hostname | tr '[:upper:]' '[:lower:]')"
KUBECTL=/usr/local/bin/kubectl
PRIVATE_INTERFACE="$(ip -o -4 address show | awk -v expected="${SERVER_IP}" \
  '{ split($4, address, "/"); if (!found && address[1] == expected) { print $2; found = 1 } }')"
[[ -n "${PRIVATE_INTERFACE}" ]] || {
  echo "No interface has the required server IP ${SERVER_IP}" >&2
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

# Traefik (Ingress controller) and ServiceLB (exposes Traefik on ports 80/443
# of the node IP) stay enabled: Part 2 routes HTTP requests by Host header.
if ! systemctl is-active --quiet k3s 2>/dev/null || \
  ! systemctl show k3s -p ExecStart --value | grep -Fq -- "--flannel-iface ${PRIVATE_INTERFACE}"; then
  INSTALLER="$(mktemp)"
  fetch_installer "${INSTALLER}"
  env \
    INSTALL_K3S_VERSION="${K3S_VERSION}" \
    INSTALL_K3S_SKIP_SELINUX_RPM=true \
    INSTALL_K3S_EXEC="server --node-name ${NODE_NAME} --node-ip ${SERVER_IP} --flannel-iface ${PRIVATE_INTERFACE} --advertise-address ${SERVER_IP} --tls-san ${SERVER_IP} --write-kubeconfig-mode 0644 --disable metrics-server" \
    sh "${INSTALLER}"
  rm -f -- "${INSTALLER}"
fi

# Let the vagrant user run `kubectl` / `k` without sudo or extra flags.
cat >/etc/profile.d/k3s-kubectl.sh <<'PROFILE'
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
alias k=kubectl
PROFILE

node_ready() {
  [[ "$("${KUBECTL}" get node "${NODE_NAME}" \
    -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)" == True ]]
}
wait_until "the K3s node to be Ready" node_ready
"${KUBECTL}" get nodes -o wide
