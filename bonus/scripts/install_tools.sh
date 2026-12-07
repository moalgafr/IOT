#!/usr/bin/env bash
# Install everything the bonus lab needs inside the (Ubuntu/Debian) project VM:
# Docker Engine, kubectl, and K3d. Safe to re-run.
set -Eeuo pipefail

# Within the supported +/-1 minor skew of the K3s v1.35 cluster.
KUBECTL_VERSION="${KUBECTL_VERSION:-v1.35.11}"
K3D_VERSION="${K3D_VERSION:-v5.9.0}"

[[ "${EUID}" -eq 0 ]] || exec sudo -E bash "$0" "$@"
. /etc/os-release
[[ "${ID}" == ubuntu || "${ID}" == debian ]] || {
  echo "This installer supports Ubuntu and Debian only" >&2
  exit 1
}
ARCH="$(dpkg --print-architecture)"

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends ca-certificates curl git gnupg

# Docker Engine from Docker's official apt repository.
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/${ID}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${ID} ${VERSION_CODENAME} stable" \
    >/etc/apt/sources.list.d/docker.list
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io
fi
systemctl enable --now docker 2>/dev/null || service docker start
# Let the invoking user run docker/k3d without sudo (effective on next login).
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != root ]]; then
  usermod -aG docker "${SUDO_USER}"
fi

# kubectl, checksum-verified.
if [[ "$(kubectl version --client -o json 2>/dev/null | grep -o '"gitVersion": *"[^"]*"' | cut -d'"' -f4)" != "${KUBECTL_VERSION}" ]]; then
  base="https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${ARCH}"
  tmp="$(mktemp -d)"
  curl -fsSL "${base}/kubectl" -o "${tmp}/kubectl"
  echo "$(curl -fsSL "${base}/kubectl.sha256")  ${tmp}/kubectl" | sha256sum -c -
  install -m 0755 "${tmp}/kubectl" /usr/local/bin/kubectl
  rm -rf -- "${tmp}"
fi

# K3d: K3s (a lightweight Kubernetes) running inside Docker containers.
if [[ "$(k3d version 2>/dev/null | awk '/^k3d version/ { print $3 }')" != "${K3D_VERSION}" ]]; then
  curl -fsSL "https://raw.githubusercontent.com/k3d-io/k3d/${K3D_VERSION}/install.sh" |
    TAG="${K3D_VERSION}" bash
fi

docker --version
kubectl version --client
k3d version
