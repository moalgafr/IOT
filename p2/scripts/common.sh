#!/usr/bin/env bash
set -Eeuo pipefail

# The pinned official Rocky box already includes curl and the EL10
# kernel-modules-extra package required by K3s. Fail clearly if a future box
# change violates that assumption instead of silently upgrading its kernel.
command -v curl >/dev/null
rpm -q "kernel-modules-extra-$(uname -r)" >/dev/null

# A recovered guest was observed with an empty fstab. Recovery boots can
# therefore leave the image's separate XFS boot partition unmounted, causing
# grubby to update an empty directory on the root volume. Resolve the labeled
# partition first, mount it explicitly, and verify an existing mount matches.
BOOT_DEVICE="$(blkid -L BOOT 2>/dev/null || true)"
[[ -n "${BOOT_DEVICE}" && -b "${BOOT_DEVICE}" ]] || {
  echo "Could not find the labeled BOOT partition" >&2
  exit 1
}
EXPECTED_BOOT_DEVICE="$(realpath -e "${BOOT_DEVICE}")"
if ! mountpoint -q /boot; then
  mount "${EXPECTED_BOOT_DEVICE}" /boot
fi
MOUNTED_BOOT_SOURCE="$(findmnt -n -o SOURCE /boot)"
MOUNTED_BOOT_DEVICE="$(realpath -e "${MOUNTED_BOOT_SOURCE}" 2>/dev/null || true)"
if [[ "${MOUNTED_BOOT_DEVICE}" != "${EXPECTED_BOOT_DEVICE}" ]]; then
  printf 'Expected /boot on %s, found %s\n' \
    "${EXPECTED_BOOT_DEVICE}" "${MOUNTED_BOOT_SOURCE}" >&2
  exit 1
fi
[[ -b "${MOUNTED_BOOT_DEVICE}" ]] || {
  echo "Could not resolve the mounted /boot block device" >&2
  exit 1
}
# Require exactly one active /boot entry and make it canonical. This also
# removes an active stale entry when a correct LABEL entry already exists.
if ! awk '
  /^[[:space:]]*#/ || NF == 0 { next }
  $2 == "/boot" {
    count++
    if ($1 == "LABEL=BOOT" && $3 == "xfs" && $4 == "defaults" &&
        $5 == "0" && $6 == "0" && NF == 6) {
      canonical++
    }
  }
  END { exit !(count == 1 && canonical == 1) }
' /etc/fstab; then
  FSTAB_TMP="$(mktemp /etc/.fstab.iot.XXXXXX)"
  trap '[[ -z "${FSTAB_TMP-}" ]] || rm -f -- "${FSTAB_TMP}"' EXIT
  awk '
    /^[[:space:]]*#/ || NF == 0 { print; next }
    $2 == "/boot" {
      print "# superseded by IOT provisioning: " $0
      next
    }
    { print }
  ' /etc/fstab >"${FSTAB_TMP}"
  printf 'LABEL=BOOT /boot xfs defaults 0 0\n' >>"${FSTAB_TMP}"
  chown --reference=/etc/fstab "${FSTAB_TMP}"
  chmod --reference=/etc/fstab "${FSTAB_TMP}"
  sync -d "${FSTAB_TMP}"
  mv -f -- "${FSTAB_TMP}" /etc/fstab
  FSTAB_TMP=""
  restorecon /etc/fstab 2>/dev/null || true
  sync -f /etc/fstab
fi

# VirtualBox's KVM paravirtual clock can jump far forward during a nested Rocky
# 10.3 reboot and stall userspace startup. TSC calibration and the emulated ACPI
# PM timer also drifted in live nested tests. Keep KVM time disabled and use the
# independent HPET device enabled by the Vagrantfile. Avoid rewriting a correct
# BLS entry on every boot, especially because a nested VM can require a forced
# power-off if it was previously running with a broken clock.
if ! grubby --info=ALL | awk '
  /^args="/ {
    seen = 1
    if ($0 !~ /(^|[ "])no-kvmclock([ "]|$)/ ||
        $0 !~ /(^|[ "])clocksource=hpet([ "]|$)/ ||
        $0 ~ /clocksource=(kvm-clock|tsc)/ ||
        $0 ~ /(^|[ "])tsc=reliable([ "]|$)/) {
      bad = 1
    }
  }
  END { exit !(seen && !bad) }
'; then
  grubby --update-kernel=ALL \
    --remove-args="clocksource=kvm-clock clocksource=tsc clocksource=hpet tsc=reliable no-kvmclock" \
    --args="no-kvmclock clocksource=hpet"
fi

# GRUB cannot replay an XFS journal. Request filesystem and device flushes before
# Vagrant can halt the VM, reducing the chance that the bootloader sees an older
# or zero-length BLS entry after an interrupted shutdown.
sync -f /boot
blockdev --flushbufs "${MOUNTED_BOOT_DEVICE}"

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
    awk '$4 ~ /^192\.168\.56\./ && !found { print $2; found = 1 }'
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

# A one-vCPU nested guest can lose wall time while it is descheduled during
# boot. Wait for chronyd to obtain a source, then apply its pending correction
# before starting Kubernetes. The timeout keeps offline provisioning usable.
if systemctl is-active --quiet chronyd 2>/dev/null; then
  if chronyc waitsync 60 0 0 1; then
    chronyc makestep
  else
    echo "Warning: chronyd did not synchronize within 60 seconds" >&2
  fi
fi

# This isolated lab uses a VirtualBox host-only network. Disabling firewalld
# avoids blocking the Kubernetes API, Flannel VXLAN, and kubelet traffic.
systemctl disable --now firewalld 2>/dev/null || true

# OpenSSH 9.8+ penalises a source address whose connections exceed
# LoginGraceTime. All Vagrant SSH traffic arrives from the NAT gateway
# 10.0.2.2, and Vagrant's boot-time probes can leave such connections open.
# One penalty then blocked `vagrant ssh` for minutes (observed 2026-11-28).
# Exempt only that gateway; every other source keeps the default penalties.
SSHD_DROPIN=/etc/ssh/sshd_config.d/10-iot-vagrant-nat.conf
SSHD_SETTING='PerSourcePenaltyExemptList 10.0.2.2'
if sshd -T 2>/dev/null | grep -qi '^persourcepenalties' &&
    [[ "$(cat "${SSHD_DROPIN}" 2>/dev/null)" != "${SSHD_SETTING}" ]]; then
  printf '%s\n' "${SSHD_SETTING}" >"${SSHD_DROPIN}"
  chmod 600 "${SSHD_DROPIN}"
  sshd -t
  systemctl reload sshd
fi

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

# On an existing cluster a unit may be stuck in "activating" because it started
# before the clock step. Restart only an installed unit that is not already
# active; first-time provisioning installs its unit after this setup finishes.
for service in k3s k3s-agent; do
  if systemctl cat "${service}.service" >/dev/null 2>&1 &&
      ! systemctl is-active --quiet "${service}.service"; then
    systemctl restart "${service}.service"
  fi
done
