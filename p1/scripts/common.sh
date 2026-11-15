#!/usr/bin/env bash
set -Eeuo pipefail

# The pinned official Rocky box already includes curl and the EL10
# kernel-modules-extra package required by K3s. Fail clearly if a future box
# change violates that assumption instead of silently upgrading its kernel.
command -v curl >/dev/null
rpm -q "kernel-modules-extra-$(uname -r)" >/dev/null

# VirtualBox exposes this Linux clock when the Vagrantfile selects its KVM
# paravirtualization interface. Prefer it over TSC in this nested lab, both now
# and after reboot; the default legacy/TSC setup lost minutes during testing.
CLOCKSOURCE_DIRECTORY=/sys/devices/system/clocksource/clocksource0
if grep -qw kvm-clock "${CLOCKSOURCE_DIRECTORY}/available_clocksource"; then
  printf 'kvm-clock\n' >"${CLOCKSOURCE_DIRECTORY}/current_clocksource"
  if [[ "$(<"${CLOCKSOURCE_DIRECTORY}/current_clocksource")" != kvm-clock ]]; then
    echo "The kernel did not select kvm-clock; inspect dmesg before continuing" >&2
    exit 1
  fi
  grubby --update-kernel=ALL --args=clocksource=kvm-clock
fi

# The current stable k3s-selinux package is not published for EL10. Keep
# SELinux installed but permissive for this disposable development cluster.
# This must happen before NetworkManager persists the private route fix.
if command -v getenforce >/dev/null 2>&1 && [[ "$(getenforce)" != "Disabled" ]]; then
  setenforce 0 || true
  sed -ri 's/^SELINUX=.*/SELINUX=permissive/' /etc/selinux/config
fi

# Vagrant's EL10 network configurator assigns 192.168.56.1 as a gateway on
# the host-only adapter. It must remain a private cluster route, never the
# guest's default route; internet downloads must use VirtualBox NAT instead.
PRIVATE_INTERFACE="$(
  ip -o -4 address show |
    awk '$4 ~ /^192\.168\.56\./ { print $2; exit }'
)"

if [[ -n "${PRIVATE_INTERFACE}" ]]; then
  PRIVATE_CONNECTION="$(
    nmcli -g GENERAL.CONNECTION device show "${PRIVATE_INTERFACE}"
  )"
  nmcli connection modify "${PRIVATE_CONNECTION}" \
    ipv4.gateway "" \
    ipv4.never-default yes \
    ipv6.never-default yes
  nmcli device reapply "${PRIVATE_INTERFACE}" >/dev/null || true
  ip route delete default dev "${PRIVATE_INTERFACE}" 2>/dev/null || true
fi

# This isolated lab uses a VirtualBox host-only network. Disabling firewalld
# avoids blocking the Kubernetes API, Flannel VXLAN, and kubelet traffic.
systemctl disable --now firewalld 2>/dev/null || true

swapoff -a
sed -ri '/^[^#].*[[:space:]]swap[[:space:]]/s/^/# /' /etc/fstab

cat >/etc/modules-load.d/k3s.conf <<'MODULES'
overlay
br_netfilter
MODULES

modprobe overlay
modprobe br_netfilter
modprobe vxlan

cat >/etc/sysctl.d/99-k3s.conf <<'SYSCTL'
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward = 1
SYSCTL

sysctl --system >/dev/null
