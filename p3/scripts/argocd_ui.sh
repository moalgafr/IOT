#!/usr/bin/env bash
# Expose the Argo CD web UI on https://localhost:8080 (Ctrl+C to stop).
set -Eeuo pipefail
exec kubectl -n argocd port-forward --address 0.0.0.0 svc/argocd-server 8080:443
