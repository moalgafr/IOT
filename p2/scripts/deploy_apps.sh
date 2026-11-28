#!/usr/bin/env bash
# Apply the three applications and the Ingress, then wait until they serve.
set -Eeuo pipefail

CONFS_DIRECTORY="${1:?manifest directory is required}"
KUBECTL=/usr/local/bin/kubectl
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

# K3s installs Traefik through a Helm job; the Ingress needs its CRDs/service.
echo "Waiting for the Traefik ingress controller..."
for _ in $(seq 1 150); do
  if "${KUBECTL}" -n kube-system get deployment traefik >/dev/null 2>&1; then
    break
  fi
  sleep 2
done
"${KUBECTL}" -n kube-system rollout status deployment/traefik --timeout=600s

# Retry: a freshly started single-node API server can briefly time out.
for attempt in $(seq 1 10); do
  if "${KUBECTL}" apply -f "${CONFS_DIRECTORY}"; then
    break
  fi
  [[ "${attempt}" -lt 10 ]] || exit 1
  echo "kubectl apply failed (attempt ${attempt}); retrying..." >&2
  sleep 10
done

for app in app-one app-two app-three; do
  "${KUBECTL}" rollout status "deployment/${app}" --timeout=600s
done

# ServiceLB publishes Traefik on the node address; wait until routing works.
for _ in $(seq 1 60); do
  if curl -fsS --max-time 5 -H 'Host: app1.com' http://192.168.56.110/ \
    | grep -q 'Hello from app1'; then
    "${KUBECTL}" get all
    "${KUBECTL}" get ingress
    exit 0
  fi
  sleep 3
done

echo "Ingress did not start routing in time" >&2
"${KUBECTL}" get all -A >&2
exit 1
