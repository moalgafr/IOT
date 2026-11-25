# Part 1 validation — 2026-11-25

Part 1's source environment was rebuilt from a fresh outer host on this
workstation. A later physical-hypervisor abort required runtime disk recovery;
the recovered cluster was then revalidated. This records observed results, not
a guarantee that arbitrary hosts support nested VMs.

## Environment

- Physical hypervisor: VirtualBox `7.2.6r172322`.
- Fresh outer VM: `moalgafr-iot-host`, UUID
  `40c245df-590c-40c0-83e9-11478aaf8257`, Ubuntu 24.04, 4 CPUs, 6144 MB RAM.
- Inside the outer VM: VirtualBox `7.2.22r175245`, Vagrant `2.4.9`.
- Inner VMs: Rocky Linux 10.3, 1 CPU, 1024 MB RAM each.
- Both nodes: K3s `v1.35.10+k3s1`.
- Source and commands inside the host: `/home/iot/IOT/p1`.

| Subject requirement | Verified result |
| --- | --- |
| Project runs inside a host VM | Host reports VirtualBox virtualization; both Vagrant VMs run inside it |
| Two Vagrant machines, login plus uppercase suffix | `moalgafrS` and `moalgafrSW`, exact guest hostnames checked |
| Dedicated private addresses | `192.168.56.110` and `192.168.56.111` |
| Passwordless SSH to both guests | Vagrant-managed private keys connect successfully |
| Distribution-published box | Official Rocky 10.3 URL and SHA-256 pinned in `Vagrantfile` |
| Server/controller and worker/agent | `k3s` active on server; `k3s-agent` active on worker |
| Working kubectl and cluster | Exactly two expected nodes, both `Ready`; only server has the control-plane label |
| Organized deliverables | `Vagrantfile`, `scripts/`, and `confs/` under `p1/` |

Kubernetes normalizes node names to lowercase (`moalgafrs`, `moalgafrsw`);
this does not change the required uppercase VM hostname suffixes.

## Checks performed

1. `scripts/create_host.sh` created a new outer Ubuntu host, and
   `scripts/bootstrap_host.sh` installed the checksum-verified VirtualBox 7.2.22
   and Vagrant 2.4.9 packages inside it.
2. The official Rocky 10.3 box downloaded with its pinned checksum. Both inner
   guests provisioned successfully, with the required names and private IPs.
3. Before and after runtime recovery, the strict checker confirmed exactly two
   K3s `v1.35.10+k3s1` nodes, both `Ready`, with the expected role services,
   InternalIPs, and Flannel endpoints.
4. The final clock configuration uses VirtualBox's minimal paravirtualization
   provider with HPET enabled. Both guest boot configurations persist
   `no-kvmclock clocksource=hpet`, avoiding the unstable nested KVM clock and
   TSC calibration seen during the rebuild. Both running kernels selected
   `hpet`; ten-second guest sleeps measured 10.009 and 10.004 seconds. No RCU
   stall, soft-lockup, kernel-panic, or kernel `BUG` pattern was present.
5. The common provisioner mounts and persists the Rocky image's separate
   `/boot` partition, requests filesystem/device flushes for BLS entries, waits
   up to 60 seconds when chronyd is active, and restarts only a non-active
   installed K3s role. Both BLS entries were non-empty, `/boot` was mounted from
   `/dev/sda3`, chrony reported `Normal` during the final checks, and each guest
   had exactly one default route.
6. Vagrant allows 300 seconds for graceful halt because observed shutdown
   latency varied widely under nested load. A direct server-first shutdown
   completed in 31 seconds total (24 seconds server, 7 seconds worker). A
   reproduced worker-first shutdown also completed cleanly but took 237 seconds
   (7 seconds worker, 230 seconds server). Routine operation uses the faster
   observed server-first sequence and sequential startup with
   `vagrant up --no-parallel`.
7. `bash scripts/tests/check_test.sh` passed all 31 mock regression cases.
   Vagrantfile validation plus Ruby and shell syntax checks also passed.
8. The final post-recovery overlay test placed pods at `10.42.0.18` on the
   server and `10.42.1.4` on the worker. Both directions received 2 of 2 ping
   packets (0% loss), and namespace `iot-p1-network-x489x` was removed.

No Part 2 applications are installed. The BusyBox pods and their IPs were
temporary test fixtures, not configuration.

## Runtime recovery during stress testing

During the startup after the shutdown tests, physical VirtualBox 7.2.6 aborted
the outer VM with a ring-0 assertion following an asynchronous flush error. The
server's monolithicSparse VMDK tail was 2,490,368 bytes short: exactly 38 64-KiB
grains. The original and a checksum copy were preserved. An independent
candidate was zero-extended to the largest referenced physical offset and
converted to a fresh VDI. The current `moalgafrS` VM uses
`box.recovered.vdi`; the worker disk was untouched.

Read-only XFS checks found the boot filesystem clean and the root filesystem
needing only ordinary journal replay. A quick check of the K3s SQLite database
and its WAL returned `ok`. The recovered server booted in 51 seconds with no XFS
or I/O errors and no failed units. The final strict checker and overlay test
passed, both running kernels used HPET, and chrony reported `Normal` after the
final `makestep`.

This recovery validates the current runtime state; it is distinct from the
source rebuild. The physical hypervisor should be upgraded to VirtualBox 7.2.22
before more repeated nested reboot/halt testing. The observed failure was on
7.2.6; this validation does not claim that 7.2.22 fixes the assertion. The disk
recovery was an ad hoc runtime operation, not an automated repository feature;
recreating the disposable environment from Git remains the supported fallback.

## Reproduce the checks

From the physical workstation's repository root:

```sh
./p1/scripts/host_sync.sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && vagrant up --no-parallel && ./scripts/check.sh'
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && ./scripts/check_network.sh'
bash p1/scripts/tests/check_test.sh
```

For a clean shutdown:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && vagrant halt moalgafrS && vagrant halt moalgafrSW'
./p1/scripts/host_ssh.sh 'sudo shutdown -h now'
```

Runtime state, disks, and the outer host's private SSH key are outside Git in
`/goinfre/moalgafr/iot-p1/`. The directory is scratch storage, not a backup, and
must not be committed or published.

## Submission status

The remote is configured as `https://github.com/moalgafr/IOT.git`. This document
records runtime validation; Git submission and peer evaluation are tracked
separately.
