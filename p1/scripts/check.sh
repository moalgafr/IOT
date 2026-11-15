#!/usr/bin/env bash
set -Eeuo pipefail

TEAM_LOGIN="${IOT_LOGIN-moalgafr}"

# Names are also used in remote shell commands. Restrict them to hostname-safe
# characters, leaving room for the two-character SW suffix.
if [[ ! "${TEAM_LOGIN}" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || \
  (( ${#TEAM_LOGIN} > 61 )); then
  echo "IOT_LOGIN must contain 1-61 letters, digits or hyphens and start with a letter or digit" >&2
  exit 1
fi

SERVER_NAME="${TEAM_LOGIN}S"
WORKER_NAME="${TEAM_LOGIN}SW"
SERVER_NODE="${SERVER_NAME,,}"
WORKER_NODE="${WORKER_NAME,,}"

PROJECT_DIRECTORY="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd -- "${PROJECT_DIRECTORY}"

command -v vagrant >/dev/null 2>&1 || {
  echo "Vagrant is not installed or is not in PATH" >&2
  exit 1
}

echo "== Vagrant machines =="
MACHINE_STATUS="$(vagrant status --machine-readable)"
for machine in "${SERVER_NAME}" "${WORKER_NAME}"; do
  if ! awk -F, -v expected="${machine}" '
    $2 == expected && $3 == "state" && $4 == "running" { found = 1 }
    END { exit !found }
  ' <<<"${MACHINE_STATUS}"; then
    echo "Expected Vagrant machine ${machine} to be running" >&2
    exit 1
  fi
  printf '%s: running\n' "${machine}"
done

check_machine() {
  local name="$1" address="$2" service="$3" unexpected_service="$4"
  local remote_command

  read -r -d '' remote_command <<EOF || true
set -eu
actual_hostname=\$(hostname)
if [ "\${actual_hostname}" != "${name}" ]; then
  echo "Expected hostname ${name}, got '\${actual_hostname}'" >&2
  exit 1
fi
if ! ip -o -4 address show | awk -v expected="${address}" '
  { split(\$4, address, "/"); if (address[1] == expected) found = 1 }
  END { exit !found }
'; then
  echo "${name} is missing private address ${address}" >&2
  exit 1
fi
if ! sudo systemctl is-active --quiet "${service}"; then
  echo "${name}: ${service} is not active" >&2
  exit 1
fi
if sudo systemctl is-active --quiet "${unexpected_service}"; then
  echo "${name}: unexpected ${unexpected_service} service is active" >&2
  exit 1
fi
printf '%s\\n' '${name}: hostname, ${address}, and ${service} verified'
EOF

  vagrant ssh "${name}" -c "${remote_command}"
}

echo
echo "== SSH, hostnames, private addresses, and K3s services =="
check_machine "${SERVER_NAME}" 192.168.56.110 k3s k3s-agent
check_machine "${WORKER_NAME}" 192.168.56.111 k3s-agent k3s

echo
echo "== K3s cluster =="
read -r -d '' CLUSTER_CHECK <<EOF || true
set -eu
# The agent service can be active before its Node object is registered.
sudo /usr/local/bin/kubectl wait --for=create \
  'node/${SERVER_NODE}' 'node/${WORKER_NODE}' --timeout=120s
actual_nodes=\$(sudo /usr/local/bin/kubectl get nodes -o name | LC_ALL=C sort)
expected_nodes=\$(printf '%s\\n' 'node/${SERVER_NODE}' 'node/${WORKER_NODE}' | LC_ALL=C sort)
if [ "\${actual_nodes}" != "\${expected_nodes}" ]; then
  printf 'Expected exactly these nodes:\\n%s\\nFound:\\n%s\\n' "\${expected_nodes}" "\${actual_nodes}" >&2
  exit 1
fi
control_plane_nodes=\$(sudo /usr/local/bin/kubectl get nodes -l node-role.kubernetes.io/control-plane -o name)
if [ "\${control_plane_nodes}" != 'node/${SERVER_NODE}' ]; then
  echo 'Expected only ${SERVER_NODE} to have the control-plane label' >&2
  exit 1
fi
sudo /usr/local/bin/kubectl wait --for=condition=Ready \
  'node/${SERVER_NODE}' 'node/${WORKER_NODE}' --timeout=120s
check_node_network() {
  node_name="\$1"
  expected_address="\$2"
  actual_addresses=\$(sudo /usr/local/bin/kubectl get node "\${node_name}" \
    -o 'jsonpath={.status.addresses[?(@.type=="InternalIP")].address}{" "}{.metadata.annotations.flannel\.alpha\.coreos\.com/public-ip}')
  if [ "\${actual_addresses}" != "\${expected_address} \${expected_address}" ]; then
    printf '%s: expected InternalIP and Flannel IP %s; got "%s"\\n' \
      "\${node_name}" "\${expected_address}" "\${actual_addresses}" >&2
    exit 1
  fi
}
check_node_network '${SERVER_NODE}' 192.168.56.110
check_node_network '${WORKER_NODE}' 192.168.56.111
sudo /usr/local/bin/kubectl get nodes -o wide
EOF

vagrant ssh "${SERVER_NAME}" -c "${CLUSTER_CHECK}"
echo "Part 1 checks passed: both expected nodes are Ready."
