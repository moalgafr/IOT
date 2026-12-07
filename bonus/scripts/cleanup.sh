#!/usr/bin/env bash
# Delete the bonus K3d cluster (GitLab data included) and its kubeconfig
# entry. Part 3's cluster "iot" is not touched.
set -Eeuo pipefail
CLUSTER_NAME="${CLUSTER_NAME:-bonus}"
K3D_BIN="$(command -v k3d)" || {
  echo "k3d is missing; nothing to clean up" >&2
  exit 1
}
docker info >/dev/null 2>&1 || DOCKER_SUDO=sudo
${DOCKER_SUDO:-} "${K3D_BIN}" cluster delete "${CLUSTER_NAME}"
if command -v kubectl >/dev/null 2>&1; then
  kubectl config delete-context "k3d-${CLUSTER_NAME}" >/dev/null 2>&1 || true
  kubectl config delete-cluster "k3d-${CLUSTER_NAME}" >/dev/null 2>&1 || true
  kubectl config delete-user "admin@k3d-${CLUSTER_NAME}" >/dev/null 2>&1 || true
  # Only clear the current context if it was this cluster's.
  if [[ "$(kubectl config current-context 2>/dev/null)" == "k3d-${CLUSTER_NAME}" ]]; then
    kubectl config unset current-context >/dev/null 2>&1 || true
  fi
fi
