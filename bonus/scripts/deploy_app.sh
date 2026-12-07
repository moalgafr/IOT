#!/usr/bin/env bash
# Point Argo CD at the GitLab project and wait until it has deployed the app
# into namespace dev. Run after setup.sh, once the project exists in GitLab
# with the app's manifests in its "manifests" directory.
#   REPO_URL=http://gitlab.gitlab.svc.cluster.local:8181/root/<project>.git ./scripts/deploy_app.sh
set -Eeuo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-bonus}"
# Optional: override the repoURL written in confs/application.yaml.
REPO_URL="${REPO_URL:-}"
CONFS="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../confs" && pwd -P)"
kubectl() { command kubectl --context "k3d-${CLUSTER_NAME}" "$@"; }

wait_until() {
  local what="$1" start="${SECONDS}" next=30
  shift
  until "$@"; do
    if (( SECONDS - start >= next )); then
      echo "Still waiting for ${what} ($(( SECONDS - start ))s)..."
      next=$(( next + 30 ))
    fi
    sleep 5
  done
}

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

# Trust Argo CD's own verdict, and only for the repo now in the spec.
app_field() {
  kubectl -n argocd get application wil-playground -o jsonpath="$1" 2>/dev/null || true
}
argocd_synced() {
  local status wanted compared problem
  status="$(app_field '{.status.sync.status}/{.status.health.status}')"
  wanted="$(app_field '{.spec.source.repoURL}')"
  compared="$(app_field '{.status.sync.comparedTo.source.repoURL}')"
  [[ "${status}" == "Synced/Healthy" && -n "${wanted}" && "${compared}" == "${wanted}" ]] && return 0
  # Surface Argo CD's own error (for example a missing or private project).
  problem="$(app_field '{.status.conditions[*].message}')"
  if [[ -n "${problem}" && "${problem}" != "${LAST_PROBLEM:-}" ]]; then
    echo "Argo CD reports: ${problem}"
    LAST_PROBLEM="${problem}"
  fi
  return 1
}
echo "Waiting for Argo CD to sync wil-playground from $(app_field '{.spec.source.repoURL}')..."
wait_until "Argo CD to sync wil-playground" argocd_synced
kubectl -n dev rollout status deployment/wil-playground --timeout=0

kubectl -n dev get pods
echo "Test the app with: curl http://localhost:8888/"
