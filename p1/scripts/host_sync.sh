#!/usr/bin/env bash
# Copy source only; keep the host VM's .vagrant state and disks untouched.
set -Eeuo pipefail
SCRIPT_DIRECTORY="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPOSITORY_DIRECTORY="$(cd -- "${SCRIPT_DIRECTORY}/../.." && pwd -P)"
tar -C "${REPOSITORY_DIRECTORY}" \
  --exclude='.vagrant' --exclude='*.log' \
  -cf - .gitignore p1 |
  "${SCRIPT_DIRECTORY}/host_ssh.sh" \
    'mkdir -p /home/iot/IOT && tar -xf - -C /home/iot/IOT'
echo "Source copied to /home/iot/IOT (existing VM state preserved)."
