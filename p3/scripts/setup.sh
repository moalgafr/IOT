#!/usr/bin/env bash
# Create the K3d cluster, install Argo CD in its own namespace, and let it
# deploy the application from the public GitHub repository into "dev".
set -Eeuo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-iot}"
ARGOCD_VERSION="${ARGOCD_VERSION:-v3.6.3}"
# Same K3s release as Parts 1 and 2, instead of k3d's built-in default.
K3S_IMAGE="${K3S_IMAGE:-rancher/k3s:v1.35.10-k3s1}"
# Optional: override the repoURL written in confs/application.yaml.
REPO_URL="${REPO_URL:-}"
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
    --image "${K3S_IMAGE}" \
    --port "8888:8888@loadbalancer" \
    --wait
else
  # Re-run on an existing cluster: make sure it is running (no-op if it is).
  k3d cluster start "${CLUSTER_NAME}" --wait
fi

# Merge the cluster into the caller's kubeconfig. k3d may have run through
# sudo, which would otherwise leave the credentials in root's home only.
mkdir -p "${HOME}/.kube"
touch "${HOME}/.kube/config"
NEW_CONFIG="$(mktemp)"
MERGED_CONFIG="$(mktemp)"
k3d kubeconfig get "${CLUSTER_NAME}" >"${NEW_CONFIG}"
KUBECONFIG="${NEW_CONFIG}:${HOME}/.kube/config" kubectl config view --flatten >"${MERGED_CONFIG}"
install -m 600 "${MERGED_CONFIG}" "${HOME}/.kube/config"
rm -f -- "${NEW_CONFIG}" "${MERGED_CONFIG}"
kubectl config use-context "k3d-${CLUSTER_NAME}"

kubectl apply -f "${CONFS}/namespaces.yaml"

# Server-side apply: the Argo CD CRDs exceed the client-side annotation limit.
kubectl apply --server-side --force-conflicts -n argocd \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
kubectl -n argocd rollout status deployment/argocd-server --timeout=600s
kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=600s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=600s

if [[ -n "${REPO_URL}" ]]; then
  # Escape characters that are special in a sed replacement.
  ESCAPED_URL="$(printf '%s' "${REPO_URL}" | sed 's/[\\&|]/\\&/g')"
  sed "s|^\([[:space:]]*repoURL:\).*|\1 ${ESCAPED_URL}|" "${CONFS}/application.yaml" |
    kubectl apply -f -
else
  kubectl apply -f "${CONFS}/application.yaml"
fi
kubectl -n argocd annotate application wil-playground \
  argocd.argoproj.io/refresh=normal --overwrite >/dev/null

# Trust Argo CD's own verdict, not just the presence of a Deployment: a stale
# Deployment can outlive a repoURL that no longer resolves.
echo "Waiting for Argo CD to sync the application into namespace dev..."
synced=false
for _ in $(seq 1 120); do
  # The status must describe the repo now in the spec, not an earlier one.
  status="$(kubectl -n argocd get application wil-playground \
    -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)"
  wanted_repo="$(kubectl -n argocd get application wil-playground \
    -o jsonpath='{.spec.source.repoURL}' 2>/dev/null || true)"
  compared_repo="$(kubectl -n argocd get application wil-playground \
    -o jsonpath='{.status.sync.comparedTo.source.repoURL}' 2>/dev/null || true)"
  if [[ "${status}" == "Synced/Healthy" && -n "${wanted_repo}" && \
        "${compared_repo}" == "${wanted_repo}" ]]; then
    kubectl -n dev rollout status deployment/wil-playground --timeout=300s
    synced=true
    break
  fi
  sleep 5
done
if [[ "${synced}" != true ]]; then
  echo "Argo CD did not sync the application (last status: ${status:-none})." >&2
  echo "Inspect it with: kubectl -n argocd describe application wil-playground" >&2
  exit 1
fi

kubectl get ns
kubectl -n dev get pods
printf '\nArgo CD admin password: %s\n' "$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d)"
echo "Open the UI with: ./scripts/argocd_ui.sh   then browse https://localhost:8080"
echo "Test the app with: curl http://localhost:8888/"
