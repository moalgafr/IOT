#!/usr/bin/env bash
# Bonus lab: create the K3d cluster "bonus" with Argo CD (namespace argocd)
# and a local GitLab (namespace gitlab). The app (namespace dev) is added
# afterwards by deploy_app.sh, once its repository exists in GitLab.
set -Eeuo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-bonus}"
ARGOCD_VERSION="${ARGOCD_VERSION:-v3.6.3}"
# Same K3s release as Parts 1-3.
K3S_IMAGE="${K3S_IMAGE:-rancher/k3s:v1.35.10-k3s1}"
GITLAB_IMAGE="${GITLAB_IMAGE:-gitlab/gitlab-ce:19.6.2-ce.0}"
CONFS="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../confs" && pwd -P)"
CONTEXT="k3d-${CLUSTER_NAME}"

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
    sleep 5
  done
}

K3D_BIN="$(command -v k3d)" || {
  echo "k3d is missing; run scripts/install_tools.sh first" >&2
  exit 1
}
# Until the user logs in again, a new docker-group member still needs sudo.
docker info >/dev/null 2>&1 || DOCKER_SUDO=sudo
docker() {
  if [[ -n "${DOCKER_SUDO:-}" ]]; then sudo docker "$@"; else command docker "$@"; fi
}
k3d() { ${DOCKER_SUDO:-} "${K3D_BIN}" "$@"; }
# Every kubectl call targets this cluster, never Part 3's.
kubectl() { command kubectl --context "${CONTEXT}" "$@"; }

# Part 3's cluster also publishes port 8888: only one lab can run at a time.
for port in 8888 8181; do
  owner="$(docker ps --filter "publish=${port}" --format '{{.Names}}' |
    grep -vx "k3d-${CLUSTER_NAME}-serverlb" || true)"
  if [[ -n "${owner}" ]]; then
    echo "Port ${port} is used by container ${owner}." >&2
    echo "Stop Part 3 first: k3d cluster stop iot" >&2
    exit 1
  fi
done

if ! k3d cluster list "${CLUSTER_NAME}" >/dev/null 2>&1; then
  # VM port 8888 -> app, VM port 8181 -> GitLab (both LoadBalancer Services).
  # Traefik (the default ingress) is not used here; disabling it saves RAM.
  k3d cluster create "${CLUSTER_NAME}" \
    --image "${K3S_IMAGE}" \
    --port "8888:8888@loadbalancer" \
    --port "8181:8181@loadbalancer" \
    --k3s-arg "--disable=traefik@server:0" \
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
KUBECONFIG="${NEW_CONFIG}:${HOME}/.kube/config" command kubectl config view --flatten >"${MERGED_CONFIG}"
install -m 600 "${MERGED_CONFIG}" "${HOME}/.kube/config"
rm -f -- "${NEW_CONFIG}" "${MERGED_CONFIG}"
command kubectl config use-context "${CONTEXT}"

# The GitLab image is about 1.4 GB to download. Load it from the VM's Docker
# instead of pulling it inside the cluster, and only once per cluster.
# (Not "k3d image import": with Docker's containerd image store it saves
# references to other platforms' layers, the node's import fails, and k3d
# still reports success. Saving only this machine's platform avoids that.)
NODE="k3d-${CLUSTER_NAME}-server-0"
in_cluster() { docker exec "${NODE}" crictl inspecti "docker.io/${GITLAB_IMAGE}" >/dev/null 2>&1; }
if ! in_cluster; then
  docker image inspect "${GITLAB_IMAGE}" >/dev/null 2>&1 || docker pull "${GITLAB_IMAGE}"
  echo "Loading ${GITLAB_IMAGE} into the cluster (a few minutes)..."
  docker save --platform "$(docker version -f '{{.Server.Os}}/{{.Server.Arch}}')" "${GITLAB_IMAGE}" |
    docker exec -i "${NODE}" ctr -n k8s.io images import - || true
  in_cluster || echo "Could not load the image; the cluster will download it from Docker Hub instead."
fi

kubectl apply -f "${CONFS}/namespaces.yaml"

# Argo CD, exactly as in Part 3. Server-side apply: its CRDs exceed the
# client-side annotation limit.
kubectl apply --server-side --force-conflicts -n argocd \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

# GitLab's root password: random, created once, kept in a Secret.
if ! kubectl -n gitlab get secret gitlab-root-password >/dev/null 2>&1; then
  kubectl -n gitlab create secret generic gitlab-root-password \
    --from-literal=password="$(openssl rand -base64 24 | tr -d '/+=')"
fi
kubectl apply -f "${CONFS}/gitlab.yaml"

kubectl -n argocd rollout status deployment/argocd-server --timeout=0
kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=0
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=0

gitlab_ready() {
  [[ "$(kubectl -n gitlab get deployment gitlab -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" == 1 ]]
}
echo "Waiting for GitLab (first boot: about 10 minutes; later starts: a few)..."
wait_until "GitLab to become ready" gitlab_ready

kubectl get ns
kubectl -n gitlab get pods,svc
printf '\nGitLab:  http://localhost:8181   user root   password %s\n' \
  "$(kubectl -n gitlab get secret gitlab-root-password -o jsonpath='{.data.password}' | base64 -d)"
printf 'Argo CD: ./scripts/argocd_ui.sh then https://localhost:8080   user admin   password %s\n' \
  "$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
echo "Next: create a public GitLab project, push confs/app/ into its manifests/ directory,"
echo "then run ./scripts/deploy_app.sh (see README.md)."
