#!/usr/bin/env bash
# Connect to the project host VM created for this workstation.
set -Eeuo pipefail
HOST_STATE="${IOT_HOST_STATE:-/goinfre/moalgafr/iot-p1}"
[[ -r "${HOST_STATE}/host_ed25519" ]] || {
  echo "Host key missing: ${HOST_STATE}/host_ed25519" >&2
  echo "Set IOT_HOST_STATE to the directory holding your host VM's SSH key." >&2
  exit 1
}
exec ssh -i "${HOST_STATE}/host_ed25519" \
  -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 \
  -o StrictHostKeyChecking=accept-new \
  -o "UserKnownHostsFile=${HOST_STATE}/known_hosts" \
  -p "${IOT_HOST_SSH_PORT:-22220}" iot@127.0.0.1 "$@"
