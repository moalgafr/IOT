# Part 1 validation — 2026-11-15

The Part 1 environment was built and tested on this workstation. This records
observed results, not a guarantee that arbitrary hosts support nested VMs.

## Environment

- Outer VM: `moalgafr-iot-host`, Ubuntu 24.04, 4 CPUs, 6144 MB RAM.
- Inside that VM: VirtualBox `7.2.6r172322`, Vagrant `2.4.9`.
- Both inner VMs: Rocky Linux 10.2, 1 CPU, 1024 MB RAM.
- Both nodes: K3s `v1.35.10+k3s1`.
- Source and commands executed inside the host: `/home/iot/IOT/p1`.

| Subject requirement | Verified result |
| --- | --- |
| Project runs inside a host VM | Host reports `systemd-detect-virt: oracle`; both Vagrant VMs run inside it |
| Two Vagrant machines, login plus uppercase suffix | `moalgafrS` and `moalgafrSW`, exact guest hostnames checked |
| Dedicated private addresses | `192.168.56.110` and `192.168.56.111` on host-only interfaces |
| Passwordless SSH to both guests | Vagrant-managed private keys connect successfully |
| Distribution-published box URL | Official Rocky image URL and SHA-256 pinned in `Vagrantfile` |
| Server/controller and worker/agent | `k3s` active on server; `k3s-agent` active on worker |
| Working kubectl and cluster | Exactly two expected nodes, both `Ready`; only server has control-plane label |
| Organized deliverables | `Vagrantfile`, `scripts/`, and `confs/` under `p1/` |

Kubernetes normalizes node names to lowercase (`moalgafrs`, `moalgafrsw`);
this does not change the required uppercase VM hostname suffixes.

## Checks performed

1. `vagrant validate`, Ruby syntax, and each shell script's syntax passed.
2. `bash scripts/tests/check_test.sh`: all 31 mock regression cases passed.
3. Both role installers were reprovisioned successfully with the private
   Flannel interface selected. The strict checker confirmed node InternalIPs
   and Flannel endpoints match the required private addresses.
4. Both VMs shut down gracefully with `vagrant halt`, then restarted with
   `vagrant up --no-provision --no-parallel`. The strict checker passed again:
   both expected nodes were `Ready` without rerunning the K3s installers.
5. After that restart, both kernels had `clocksource=kvm-clock` in their boot
   arguments and actually selected `kvm-clock`. Each five-second clock test
   measured five seconds. No unstable-clocksource message was found.
6. The real overlay-network test passed before and after restart. The final
   test used pod IPs `10.42.0.6` and `10.42.1.3`; both directions received
   2 of 2 ping packets (0% loss). These pod IPs are ephemeral, not config.
7. Both temporary test namespaces were deleted. Only the standard namespaces
   remained; CoreDNS was running. No Part 2 applications were installed.
8. A subsequent normal `vagrant up --no-parallel` reran only the common
   provisioners, as intended. The strict check passed and both machines had
   exactly one default route, through NAT. Their clocks remained on `kvm-clock`.

The outer VM was created using the commands subsequently captured in
`scripts/create_host.sh`. That helper's validation/rendering paths were tested
with mocks; a second real outer VM was not created just to retest the wrapper.
`scripts/bootstrap_host.sh` was run successfully inside the real host VM.

## Reproduce the checks

From the physical workstation's repository root:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && ./scripts/check.sh'
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && ./scripts/check_network.sh'
bash p1/scripts/tests/check_test.sh
```

Detailed local logs are outside Git in `/goinfre/moalgafr/iot-p1/`, including
`final-restart-check.log`, `final-clock-and-state.log`, and
`final-startup-check.log`. That directory also
contains VM state and a private SSH key: do not commit or publish it. It is
scratch storage, not a backup; the source can recreate the environment.

## Submission status

The remote is configured as `https://github.com/moalgafr/IOT.git`.
No commit or push was made during the runtime validation recorded above.
Git submission and the peer evaluation are separate from these runtime checks.
