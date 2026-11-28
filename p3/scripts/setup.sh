#!/usr/bin/env bash
# Create the K3d cluster, install Argo CD in its own namespace, and let it
# deploy the application from the public GitHub repository into "dev".
set -Eeuo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-iot}"
ARGOCD_VERSION="${ARGOCD_VERSION:-v3.6.3}"
CONFS="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../confs" && pwd -P)"

K3D_BIN="$(command -v k3d)" || {
  echo "k3d is missing; run scripts/install_tools.sh first" >&2
  exit 1
}
# Until the user logs in again, a new docker-group member still needs sudo.
docker info >/dev/null 2>&1 || DOCKER_SUDO=sudo
k3d() { ${DOCKER_SUDO:-} "${K3D_BIN}" "$@"; }

if ! k3d cluster list "${CLUSTER_NAME}" >/dev/null 2>&1; then
  # Port 8888 on this VM -> K3d load balancer -> the app's LoadBalancer service.
  k3d cluster create "${CLUSTER_NAME}" \
    --port "8888:8888@loadbalancer" \
    --wait
fi
mkdir -p "${HOME}/.kube"
k3d kubeconfig get "${CLUSTER_NAME}" >"${HOME}/.kube/config"
chmod 600 "${HOME}/.kube/config"

kubectl apply -f "${CONFS}/namespaces.yaml"

# Server-side apply: the Argo CD CRDs exceed the client-side annotation limit.
kubectl apply --server-side --force-conflicts -n argocd \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
kubectl -n argocd rollout status deployment/argocd-server --timeout=600s
kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=600s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=600s

kubectl apply -f "${CONFS}/application.yaml"

echo "Waiting for Argo CD to sync the application into namespace dev..."
for _ in $(seq 1 120); do
  if kubectl -n dev get deployment wil-playground >/dev/null 2>&1; then
    kubectl -n dev rollout status deployment/wil-playground --timeout=300s
    break
  fi
  sleep 5
done

kubectl get ns
kubectl -n dev get pods
printf '\nArgo CD admin password: %s\n' "$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d)"
echo "Open the UI with: ./scripts/argocd_ui.sh   then browse https://localhost:8080"
echo "Test the app with: curl http://localhost:8888/"
