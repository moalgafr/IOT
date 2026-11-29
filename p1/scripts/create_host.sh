#!/usr/bin/env bash
# Create the outer project VM on a Linux workstation with VirtualBox 7.2.
set -Eeuo pipefail
umask 077

die() { echo "$*" >&2; exit 1; }
[[ $# -eq 1 && "$1" == /* ]] || die "Usage: $0 /absolute/path/to/new-state-directory"
STATE_PARENT="$(cd -- "$(dirname -- "$1")" && pwd -P)"
STATE_DIRECTORY="${STATE_PARENT}/$(basename -- "$1")"
[[ ! -e "${STATE_DIRECTORY}" && ! -L "${STATE_DIRECTORY}" ]] || \
  die "Refusing existing state path: ${STATE_DIRECTORY}"

VM_NAME="${IOT_HOST_VM_NAME:-moalgafr-iot-host}"
[[ "${VM_NAME}" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || \
  die "IOT_HOST_VM_NAME must be a lowercase hostname of at most 63 characters"
SSH_PORT="${IOT_HOST_SSH_PORT:-22220}"
[[ "${SSH_PORT}" =~ ^[0-9]{1,5}$ ]] && \
  (( 10#${SSH_PORT} >= 1024 && 10#${SSH_PORT} <= 65535 )) || \
  die "IOT_HOST_SSH_PORT must be between 1024 and 65535"
SSH_PORT="$((10#${SSH_PORT}))"

for command_name in curl sha256sum qemu-img VBoxManage xorriso ssh-keygen awk sed df; do
  command -v "${command_name}" >/dev/null || die "Missing prerequisite: ${command_name}"
done
[[ "$(VBoxManage --version)" == 7.2.* ]] || \
  die "VirtualBox 7.2.x is required; older providers may hide Rocky Linux CPU features"
REGISTERED_VMS="$(VBoxManage list vms)"
if awk -v name="\"${VM_NAME}\"" '$1 == name { found = 1 } END { exit !found }' \
  <<<"${REGISTERED_VMS}"; then
  die "Refusing existing registered VM: ${VM_NAME}"
fi
FREE_KIB="$(df -Pk -- "${STATE_PARENT}" | awk 'NR == 2 { print $4 }')"
[[ "${FREE_KIB}" =~ ^[0-9]+$ ]] && (( FREE_KIB >= 24 * 1024 * 1024 )) || \
  die "At least 24 GiB free is required on the state filesystem"

SCRIPT_DIRECTORY="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
TEMPLATE_DIRECTORY="${SCRIPT_DIRECTORY}/../confs"
[[ -r "${TEMPLATE_DIRECTORY}/host-user-data.yaml.in" && \
   -r "${TEMPLATE_DIRECTORY}/host-meta-data.yaml.in" ]] || die "Cloud-init templates are missing"

# Pin both the release date and checksum. For a future image, update both after
# verifying Ubuntu's signed SHA256SUMS manifest; never bypass a mismatch.
IMAGE_URL=https://cloud-images.ubuntu.com/releases/noble/release-20261017/ubuntu-24.04-server-cloudimg-amd64.img
IMAGE_SHA256=04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94
mkdir -- "${STATE_DIRECTORY}"
trap 'echo "Creation stopped. Files and any registered VM are retained in ${STATE_DIRECTORY}; inspect them before retrying with a fresh directory." >&2' ERR

curl -4 -fL --retry 5 --connect-timeout 30 --speed-limit 1024 --speed-time 60 \
  "${IMAGE_URL}" -o "${STATE_DIRECTORY}/ubuntu-cloud.img"
if ! printf '%s  %s\n' "${IMAGE_SHA256}" "${STATE_DIRECTORY}/ubuntu-cloud.img" | sha256sum -c -; then
  die "Ubuntu checksum mismatch. Files retained in ${STATE_DIRECTORY}; verify the source before updating the pin."
fi
ssh-keygen -q -t ed25519 -N '' -C iot-host -f "${STATE_DIRECTORY}/host_ed25519"
SSH_PUBLIC_KEY="$(<"${STATE_DIRECTORY}/host_ed25519.pub")"
INSTANCE_ID="iid-iot-$(date -u +%Y%m%dT%H%M%S)-${RANDOM}-${RANDOM}"
sed -e "s|@@HOSTNAME@@|${VM_NAME}|g" -e "s|@@SSH_PUBLIC_KEY@@|${SSH_PUBLIC_KEY}|g" \
  "${TEMPLATE_DIRECTORY}/host-user-data.yaml.in" >"${STATE_DIRECTORY}/user-data"
sed -e "s|@@HOSTNAME@@|${VM_NAME}|g" -e "s|@@INSTANCE_ID@@|${INSTANCE_ID}|g" \
  "${TEMPLATE_DIRECTORY}/host-meta-data.yaml.in" >"${STATE_DIRECTORY}/meta-data"
xorriso -as mkisofs -o "${STATE_DIRECTORY}/seed.iso" -V cidata -J -r \
  "${STATE_DIRECTORY}/user-data" "${STATE_DIRECTORY}/meta-data"
qemu-img convert -f qcow2 -O vdi "${STATE_DIRECTORY}/ubuntu-cloud.img" "${STATE_DIRECTORY}/host.vdi"
VBoxManage modifymedium disk "${STATE_DIRECTORY}/host.vdi" --resize 49152
VBoxManage createvm --name "${VM_NAME}" --ostype Ubuntu_64 --basefolder "${STATE_DIRECTORY}" --register
VBoxManage modifyvm "${VM_NAME}" --memory 6144 --cpus 4 --nested-hw-virt on \
  --ioapic on --graphicscontroller vmsvga --vram 16 --nic1 nat \
  --nat-pf1 "hostssh,tcp,127.0.0.1,${SSH_PORT},,22" \
  --boot1 disk --boot2 dvd --boot3 none --boot4 none \
  --uart1 0x3F8 4 --uart-mode1 file "${STATE_DIRECTORY}/host-console.log"
VBoxManage storagectl "${VM_NAME}" --name SATA --add sata --controller IntelAhci --portcount 2
VBoxManage storageattach "${VM_NAME}" --storagectl SATA --port 0 --device 0 \
  --type hdd --medium "${STATE_DIRECTORY}/host.vdi"
VBoxManage storageattach "${VM_NAME}" --storagectl SATA --port 1 --device 0 \
  --type dvddrive --medium "${STATE_DIRECTORY}/seed.iso"
VBoxManage startvm "${VM_NAME}" --type headless

printf '\nHost VM launched. Wait for SSH, then run:\n'
printf 'export IOT_HOST_STATE=%q\nexport IOT_HOST_SSH_PORT=%q\n' "${STATE_DIRECTORY}" "${SSH_PORT}"
printf '%q "cloud-init status --wait"\n' "${SCRIPT_DIRECTORY}/host_ssh.sh"
printf '%q\n' "${SCRIPT_DIRECTORY}/host_sync.sh"
printf '%q "sudo bash /home/iot/IOT/p1/scripts/bootstrap_host.sh"\n' "${SCRIPT_DIRECTORY}/host_ssh.sh"
printf '%q "cd /home/iot/IOT/p1 && vagrant up --no-parallel && ./scripts/check.sh"\n' "${SCRIPT_DIRECTORY}/host_ssh.sh"
