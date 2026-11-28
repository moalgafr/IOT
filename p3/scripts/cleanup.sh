#!/usr/bin/env bash
# Delete the Part 3 K3d cluster and its entry in the caller's kubeconfig.
set -Eeuo pipefail
CLUSTER_NAME="${CLUSTER_NAME:-iot}"
K3D_BIN="$(command -v k3d)" || {
  echo "k3d is missing; nothing to clean up" >&2
  exit 1
}
docker info >/dev/null 2>&1 || DOCKER_SUDO=sudo
${DOCKER_SUDO:-} "${K3D_BIN}" cluster delete "${CLUSTER_NAME}"
# setup.sh merged the cluster into ~/.kube/config; drop it there as well.
if command -v kubectl >/dev/null 2>&1; then
  kubectl config delete-context "k3d-${CLUSTER_NAME}" >/dev/null 2>&1 || true
  kubectl config delete-cluster "k3d-${CLUSTER_NAME}" >/dev/null 2>&1 || true
  kubectl config delete-user "admin@k3d-${CLUSTER_NAME}" >/dev/null 2>&1 || true
  kubectl config unset current-context >/dev/null 2>&1 || true
fi
