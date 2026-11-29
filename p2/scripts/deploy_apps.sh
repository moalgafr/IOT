#!/usr/bin/env bash
# Apply the three applications and the Ingress, then wait until they serve.
set -Eeuo pipefail

CONFS_DIRECTORY="${1:?manifest directory is required}"
KUBECTL=/usr/local/bin/kubectl
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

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

# K3s installs Traefik through a Helm job; the Ingress needs its CRDs/service.
traefik_exists() { "${KUBECTL}" -n kube-system get deployment traefik >/dev/null 2>&1; }
wait_until "the Traefik deployment to be created" traefik_exists
# --timeout=0: watch until the rollout finishes, however long it takes.
"${KUBECTL}" -n kube-system rollout status deployment/traefik --timeout=0

# Retry: a freshly started single-node API server can briefly time out.
until "${KUBECTL}" apply -f "${CONFS_DIRECTORY}"; do
  echo "kubectl apply failed; retrying in 10 s..."
  sleep 10
done

for app in app-one app-two app-three; do
  "${KUBECTL}" rollout status "deployment/${app}" --timeout=0
done

# ServiceLB publishes Traefik on the node address; wait until routing works.
ingress_routes() {
  curl -fsS --max-time 5 -H 'Host: app1.com' http://192.168.56.110/ 2>/dev/null |
    grep -q 'Hello from app1'
}
wait_until "the Ingress to route app1.com" ingress_routes
"${KUBECTL}" get all
"${KUBECTL}" get ingress
