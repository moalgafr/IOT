#!/usr/bin/env bash
# Run inside a freshly created Ubuntu 24.04 project host VM, not the physical PC.
set -Eeuo pipefail

[[ "${EUID}" -eq 0 ]] || { echo "Run with sudo inside the host VM" >&2; exit 1; }
systemd-detect-virt --vm >/dev/null || {
  echo "Refusing to install host tools outside a virtual machine" >&2
  exit 1
}
. /etc/os-release
[[ "${ID}" == ubuntu && "${VERSION_ID}" == 24.04 ]] || {
  echo "This bootstrap supports Ubuntu 24.04 only" >&2
  exit 1
}
[[ "$(dpkg --print-architecture)" == amd64 ]] || {
  echo "This bootstrap requires an amd64 host VM" >&2
  exit 1
}
grep -Eq '\b(vmx|svm)\b' /proc/cpuinfo || {
  echo "Enable nested virtualization on the outer VM before continuing" >&2
  exit 1
}

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates curl git build-essential "linux-headers-$(uname -r)"

VAGRANT_VERSION=2.4.9
VAGRANT_DEB="vagrant_${VAGRANT_VERSION}-1_amd64.deb"
VAGRANT_SHA256=42d830d05e6e9e647f8a5c854d9f5295e319dac74edd37d54b97b4f29cbbd70d
VBOX_VERSION=7.2.22
VBOX_DEB="virtualbox-7.2_${VBOX_VERSION}-175245~Ubuntu~noble_amd64.deb"
VBOX_SHA256=426f192dc4515cd02a687a39408c0b6b0d7741de77ff7c345efd92e6090c96ee
DOWNLOAD_DIR="$(mktemp -d /var/tmp/iot-host-bootstrap.XXXXXX)"
trap 'rm -f -- "${DOWNLOAD_DIR}/${VAGRANT_DEB}" "${DOWNLOAD_DIR}/${VBOX_DEB}"; rmdir -- "${DOWNLOAD_DIR}"' EXIT
curl -4 -fL --retry 5 --connect-timeout 30 --speed-limit 1024 --speed-time 60 \
  "https://download.virtualbox.org/virtualbox/${VBOX_VERSION}/${VBOX_DEB}" \
  -o "${DOWNLOAD_DIR}/${VBOX_DEB}"
printf '%s  %s\n' "${VBOX_SHA256}" "${DOWNLOAD_DIR}/${VBOX_DEB}" | sha256sum -c -
apt-get install -y --no-install-recommends "${DOWNLOAD_DIR}/${VBOX_DEB}"
curl -4 -fL --retry 5 --connect-timeout 30 --speed-limit 1024 --speed-time 60 \
  "https://releases.hashicorp.com/vagrant/${VAGRANT_VERSION}/${VAGRANT_DEB}" \
  -o "${DOWNLOAD_DIR}/${VAGRANT_DEB}"
printf '%s  %s\n' "${VAGRANT_SHA256}" "${DOWNLOAD_DIR}/${VAGRANT_DEB}" | sha256sum -c -
apt-get install -y "${DOWNLOAD_DIR}/${VAGRANT_DEB}"
modprobe vboxdrv
vagrant --version
VBoxManage --version
