#!/usr/bin/env bash
# Delete the Part 3 K3d cluster.
set -Eeuo pipefail
docker info >/dev/null 2>&1 || DOCKER_SUDO=sudo
${DOCKER_SUDO:-} "$(command -v k3d)" cluster delete "${CLUSTER_NAME:-iot}"
