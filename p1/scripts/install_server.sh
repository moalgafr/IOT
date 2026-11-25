#!/usr/bin/env bash
set -Eeuo pipefail

SERVER_IP="${1:?server IP is required}"
CLUSTER_TOKEN="${2:?cluster token is required}"
K3S_VERSION="${3:?K3s version is required}"
NODE_NAME="$(hostname | tr '[:upper:]' '[:lower:]')"
PRIVATE_INTERFACE="$(ip -o -4 address show | awk -v expected="${SERVER_IP}" \
  '{ split($4, address, "/"); if (!found && address[1] == expected) { print $2; found = 1 } }')"
[[ -n "${PRIVATE_INTERFACE}" ]] || {
  echo "No interface has the required server IP ${SERVER_IP}" >&2
  exit 1
}

# Also apply this setting to a cluster provisioned before the private-interface
# fix. Both VirtualBox NAT adapters otherwise advertise the same 10.0.2.15.
if ! systemctl is-active --quiet k3s 2>/dev/null || \
  ! systemctl show k3s -p ExecStart --value | grep -Fq -- "--flannel-iface ${PRIVATE_INTERFACE}"; then
  curl -4 --retry 5 --retry-delay 3 --retry-all-errors \
    --connect-timeout 10 --max-time 120 -sfL https://get.k3s.io | env \
    INSTALL_K3S_VERSION="${K3S_VERSION}" \
    INSTALL_K3S_SKIP_SELINUX_RPM=true \
    K3S_TOKEN="${CLUSTER_TOKEN}" \
    INSTALL_K3S_EXEC="server --node-name ${NODE_NAME} --node-ip ${SERVER_IP} --flannel-iface ${PRIVATE_INTERFACE} --advertise-address ${SERVER_IP} --tls-san ${SERVER_IP} --write-kubeconfig-mode 0644 --disable traefik --disable servicelb --disable metrics-server --disable local-storage" \
    sh -
fi

for _ in $(seq 1 60); do
  if /usr/local/bin/kubectl get --raw=/readyz >/dev/null 2>&1 && \
    /usr/local/bin/kubectl get node "${NODE_NAME}" >/dev/null 2>&1; then
    /usr/local/bin/kubectl wait \
      --for=condition=Ready "node/${NODE_NAME}" --timeout=120s
    /usr/local/bin/kubectl get nodes -o wide
    exit 0
  fi
  sleep 2
done

echo "K3s server did not become ready in time" >&2
journalctl -u k3s --no-pager -n 100 >&2
exit 1
