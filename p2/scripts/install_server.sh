#!/usr/bin/env bash
# Install K3s in server mode with its bundled Traefik ingress controller.
set -Eeuo pipefail

SERVER_IP="${1:?server IP is required}"
K3S_VERSION="${2:?K3s version is required}"
NODE_NAME="$(hostname | tr '[:upper:]' '[:lower:]')"
PRIVATE_INTERFACE="$(ip -o -4 address show | awk -v expected="${SERVER_IP}" \
  '{ split($4, address, "/"); if (!found && address[1] == expected) { print $2; found = 1 } }')"
[[ -n "${PRIVATE_INTERFACE}" ]] || {
  echo "No interface has the required server IP ${SERVER_IP}" >&2
  exit 1
}

# Traefik (Ingress controller) and ServiceLB (exposes Traefik on ports 80/443
# of the node IP) stay enabled: Part 2 routes HTTP requests by Host header.
if ! systemctl is-active --quiet k3s 2>/dev/null || \
  ! systemctl show k3s -p ExecStart --value | grep -Fq -- "--flannel-iface ${PRIVATE_INTERFACE}"; then
  curl -4 --retry 5 --retry-delay 3 --retry-all-errors \
    --connect-timeout 10 --max-time 120 -sfL https://get.k3s.io | env \
    INSTALL_K3S_VERSION="${K3S_VERSION}" \
    INSTALL_K3S_SKIP_SELINUX_RPM=true \
    INSTALL_K3S_EXEC="server --node-name ${NODE_NAME} --node-ip ${SERVER_IP} --flannel-iface ${PRIVATE_INTERFACE} --advertise-address ${SERVER_IP} --tls-san ${SERVER_IP} --write-kubeconfig-mode 0644 --disable metrics-server" \
    sh -
fi

# Let the vagrant user run `kubectl` / `k` without sudo or extra flags.
cat >/etc/profile.d/k3s-kubectl.sh <<'PROFILE'
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
alias k=kubectl
PROFILE

for _ in $(seq 1 90); do
  if /usr/local/bin/kubectl get --raw=/readyz >/dev/null 2>&1 && \
    /usr/local/bin/kubectl get node "${NODE_NAME}" >/dev/null 2>&1; then
    /usr/local/bin/kubectl wait --for=condition=Ready "node/${NODE_NAME}" --timeout=180s
    /usr/local/bin/kubectl get nodes -o wide
    exit 0
  fi
  sleep 2
done

echo "K3s server did not become ready in time" >&2
journalctl -u k3s --no-pager -n 100 >&2
exit 1
