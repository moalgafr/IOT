#!/usr/bin/env bash
# Expose the bonus cluster's Argo CD web UI on https://localhost:8080
# (Ctrl+C to stop). GitLab needs no such script: it is already published on
# http://localhost:8181 through the K3d load balancer.
set -Eeuo pipefail
CLUSTER_NAME="${CLUSTER_NAME:-bonus}"
exec kubectl --context "k3d-${CLUSTER_NAME}" -n argocd \
  port-forward --address 0.0.0.0 svc/argocd-server 8080:443
