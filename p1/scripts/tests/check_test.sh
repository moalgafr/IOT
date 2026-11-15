#!/usr/bin/env bash
set -Eeuo pipefail

# Symlinks to this file provide an isolated fake host/guest command environment.
# The real check.sh remote commands execute against these fixtures.
case "${0##*/}" in
  vagrant)
    [[ "$PWD" == "${MOCK_PROJECT_DIRECTORY}" ]] || exit 91
    if [[ "$1" == status ]]; then
      printf '0,%sS,state,running\n' "${IOT_LOGIN}"
      case "${MOCK_CASE}" in
        missing_vm) ;;
        stopped_vm) printf '0,%sSW,state,poweroff\n' "${IOT_LOGIN}" ;;
        *) printf '0,%sSW,state,running\n' "${IOT_LOGIN}" ;;
      esac
    elif [[ "$1" == ssh && "$3" == -c ]]; then
      export MOCK_MACHINE="$2"
      if [[ "${MOCK_CASE}" == failed_ssh && "$2" == "${IOT_LOGIN}SW" ]]; then
        exit 255
      fi
      bash -c "$4"
    else
      exit 92
    fi
    exit
    ;;
  hostname)
    if [[ "${MOCK_MACHINE}" == "${IOT_LOGIN}SW" ]]; then
      case "${MOCK_CASE}" in
        wrong_hostname) echo unexpected; exit ;;
        missing_hostname) exit ;;
      esac
    fi
    printf '%s\n' "${MOCK_MACHINE}"
    exit
    ;;
  ip)
    address=192.168.56.110
    if [[ "${MOCK_MACHINE}" == "${IOT_LOGIN}SW" ]]; then
      address=192.168.56.111
      case "${MOCK_CASE}" in
        wrong_ip) address=192.168.56.112 ;;
        substring_ip) address=192.168.56.1111 ;;
        missing_ip) exit ;;
      esac
    fi
    printf '3: enp0s8 inet %s/24 brd 192.168.56.255 scope global enp0s8\n' "${address}"
    exit
    ;;
  sudo)
    command_name="${1##*/}"
    shift
    case "${command_name}" in
      systemctl|kubectl) exec "${MOCK_BIN}/${command_name}" "$@" ;;
      *) exit 93 ;;
    esac
    ;;
  systemctl)
    [[ "$1" == is-active && "$2" == --quiet ]] || exit 94
    active_service=k3s
    if [[ "${MOCK_MACHINE}" == "${IOT_LOGIN}SW" ]]; then
      active_service=k3s-agent
      case "${MOCK_CASE}" in
        wrong_service) active_service=k3s ;;
        inactive_service) exit 3 ;;
        both_services) exit 0 ;;
      esac
    fi
    [[ "$3" == "${active_service}" ]]
    exit
    ;;
  kubectl)
    server_node="${IOT_LOGIN,,}s"
    worker_node="${IOT_LOGIN,,}sw"
    if [[ "$1" == get && "$2" == nodes ]]; then
      if [[ "$3" == -l ]]; then
        case "${MOCK_CASE}" in
          missing_label) ;;
          wrong_label) printf 'node/%s\n' "${worker_node}" ;;
          both_labels) printf 'node/%s\nnode/%s\n' "${server_node}" "${worker_node}" ;;
          *) printf 'node/%s\n' "${server_node}" ;;
        esac
      elif [[ "$3" == -o && "$4" == name ]]; then
        printf 'node/%s\n' "${server_node}"
        case "${MOCK_CASE}" in
          missing_node) ;;
          wrong_node) echo node/unexpected ;;
          transient_registration)
            if [[ -f "${MOCK_BIN}/registered" ]]; then
              printf 'node/%s\n' "${worker_node}"
            fi
            ;;
          *) printf 'node/%s\n' "${worker_node}" ;;
        esac
        if [[ "${MOCK_CASE}" == extra_node ]]; then
          echo node/unexpected
        fi
      elif [[ "$3" == -o && "$4" == wide ]]; then
        printf 'NAME STATUS\n%s Ready\n%s Ready\n' "${server_node}" "${worker_node}"
      else
        exit 95
      fi
    elif [[ "$1" == get && "$2" == node ]]; then
      [[ "$4" == -o && "$5" == 'jsonpath={.status.addresses[?(@.type=="InternalIP")].address}{" "}{.metadata.annotations.flannel\.alpha\.coreos\.com/public-ip}' ]] || exit 99
      case "$3" in
        "${server_node}") internal_ip=192.168.56.110 ;;
        "${worker_node}") internal_ip=192.168.56.111 ;;
        *) exit 100 ;;
      esac
      flannel_ip="${internal_ip}"
      if [[ "${MOCK_CASE}" == nat_flannel ]]; then flannel_ip=10.0.2.15; fi
      if [[ "$3" == "${server_node}" && "${MOCK_CASE}" == wrong_server_internal_ip ]]; then
        internal_ip=10.0.2.15
      fi
      if [[ "$3" == "${worker_node}" ]]; then
        case "${MOCK_CASE}" in
          wrong_internal_ip) internal_ip=10.0.2.15 ;;
          missing_internal_ip) internal_ip='' ;;
          wrong_worker_flannel) flannel_ip=10.0.2.15 ;;
          missing_flannel) flannel_ip='' ;;
        esac
      fi
      printf '%s %s' "${internal_ip}" "${flannel_ip}"
    elif [[ "$1" == wait ]]; then
      [[ "$*" == *"node/${server_node}"* && "$*" == *"node/${worker_node}"* ]] || exit 96
      case "$2" in
        --for=create)
          if [[ "${MOCK_CASE}" == missing_node ]]; then
            printf 'Timed out waiting for node/%s to be created\n' "${worker_node}" >&2
            exit 1
          fi
          if [[ "${MOCK_CASE}" == transient_registration ]]; then
            touch "${MOCK_BIN}/registered"
          fi
          printf 'node/%s created\nnode/%s created\n' "${server_node}" "${worker_node}"
          ;;
        --for=condition=Ready)
          if [[ "${MOCK_CASE}" == not_ready ]]; then
            printf 'Timed out waiting for node/%s to become Ready\n' "${worker_node}" >&2
            exit 1
          fi
          printf 'node/%s condition met\nnode/%s condition met\n' "${server_node}" "${worker_node}"
          ;;
        *) exit 98 ;;
      esac
    else
      exit 97
    fi
    exit
    ;;
esac

SCRIPT_DIRECTORY="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
export MOCK_PROJECT_DIRECTORY="$(cd -- "${SCRIPT_DIRECTORY}/../.." && pwd -P)"
TEST_DIRECTORY="$(mktemp -d -t iot-p1-check-test.XXXXXX)"
trap 'rm -f -- "${TEST_DIRECTORY}/vagrant" "${TEST_DIRECTORY}/hostname" "${TEST_DIRECTORY}/ip" "${TEST_DIRECTORY}/sudo" "${TEST_DIRECTORY}/systemctl" "${TEST_DIRECTORY}/kubectl" "${TEST_DIRECTORY}/output" "${TEST_DIRECTORY}/registered"; rmdir -- "${TEST_DIRECTORY}"' EXIT
export MOCK_BIN="${TEST_DIRECTORY}"
export PATH="${TEST_DIRECTORY}:${PATH}"
for mock_command in vagrant hostname ip sudo systemctl kubectl; do
  ln -s -- "${SCRIPT_DIRECTORY}/check_test.sh" "${TEST_DIRECTORY}/${mock_command}"
done

# Start outside p1 to prove check.sh resolves its own project directory.
cd -- "${TEST_DIRECTORY}"
passed=0
run_case() {
  local fixture="$1" expected_status="$2" expected_text="$3"
  local login="${4-moalgafr}" status=0
  rm -f -- "${TEST_DIRECTORY}/registered"
  IOT_LOGIN="${login}" MOCK_CASE="${fixture}" \
    "${MOCK_PROJECT_DIRECTORY}/scripts/check.sh" >"${TEST_DIRECTORY}/output" 2>&1 || status=$?

  if { [[ "${expected_status}" == pass ]] && (( status != 0 )); } || \
    { [[ "${expected_status}" == fail ]] && (( status == 0 )); } || \
    ! grep -Fq -- "${expected_text}" "${TEST_DIRECTORY}/output"; then
    printf 'FAIL %s (exit %s, expected %s):\n' "${fixture}" "${status}" "${expected_status}" >&2
    sed -n '1,100p' "${TEST_DIRECTORY}/output" >&2
    exit 1
  fi
  printf 'PASS %s\n' "${fixture}"
  passed=$((passed + 1))
}

run_case healthy pass 'Part 1 checks passed'
run_case custom_login pass 'Part 1 checks passed' Team-42
run_case transient_registration pass 'Part 1 checks passed'
run_case missing_vm fail 'Expected Vagrant machine moalgafrSW to be running'
run_case stopped_vm fail 'Expected Vagrant machine moalgafrSW to be running'
run_case failed_ssh fail '== SSH, hostnames'
run_case wrong_hostname fail 'Expected hostname moalgafrSW'
run_case missing_hostname fail 'Expected hostname moalgafrSW'
run_case wrong_ip fail 'missing private address 192.168.56.111'
run_case substring_ip fail 'missing private address 192.168.56.111'
run_case missing_ip fail 'missing private address 192.168.56.111'
run_case wrong_service fail 'k3s-agent is not active'
run_case inactive_service fail 'k3s-agent is not active'
run_case both_services fail 'unexpected k3s service is active'
run_case missing_node fail 'Timed out waiting for node/moalgafrsw to be created'
run_case wrong_node fail 'Expected exactly these nodes'
run_case extra_node fail 'Expected exactly these nodes'
run_case missing_label fail 'Expected only moalgafrs to have the control-plane label'
run_case wrong_label fail 'Expected only moalgafrs to have the control-plane label'
run_case both_labels fail 'Expected only moalgafrs to have the control-plane label'
run_case not_ready fail 'Timed out waiting for node/moalgafrsw to become Ready'
run_case wrong_internal_ip fail 'moalgafrsw: expected InternalIP and Flannel IP 192.168.56.111'
run_case wrong_server_internal_ip fail 'moalgafrs: expected InternalIP and Flannel IP 192.168.56.110'
run_case missing_internal_ip fail 'moalgafrsw: expected InternalIP and Flannel IP 192.168.56.111'
run_case nat_flannel fail 'moalgafrs: expected InternalIP and Flannel IP 192.168.56.110'
run_case wrong_worker_flannel fail 'moalgafrsw: expected InternalIP and Flannel IP 192.168.56.111'
run_case missing_flannel fail 'moalgafrsw: expected InternalIP and Flannel IP 192.168.56.111'
run_case empty_login fail 'IOT_LOGIN must contain' ''
run_case unsafe_login fail 'IOT_LOGIN must contain' 'bad;echo injected'
run_case invalid_login fail 'IOT_LOGIN must contain' '-invalid'
run_case long_login fail 'IOT_LOGIN must contain' abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghij

printf '%s mock regression checks passed. No VMs were started.\n' "${passed}"
