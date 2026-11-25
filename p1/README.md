# Part 1 — K3s and Vagrant

See [VALIDATION.md](VALIDATION.md) for the current rebuild record.

This environment creates two Rocky Linux 10.3 virtual machines:

| VM | Role | Private IP | Resources |
| --- | --- | --- | --- |
| `moalgafrS` | K3s server/controller | `192.168.56.110` | 1 CPU, 1024 MB |
| `moalgafrSW` | K3s agent/worker | `192.168.56.111` | 1 CPU, 1024 MB |

The official Rocky box URL and its SHA-256 checksum are pinned in the
`Vagrantfile`. Vagrant manages passwordless SSH keys. K3s is pinned to
`v1.35.10+k3s1`, which runs as a two-node cluster at the recommended minimal
guest size. Optional workloads are disabled to conserve memory; cluster DNS
remains enabled.

## Host requirements

- A Linux host **virtual machine**, as required by the general guidelines
- Nested hardware virtualization exposed to that VM (`vmx` or `svm` CPU flag)
- VirtualBox 7.2.22 and Vagrant 2.4.9 installed **inside that VM**
- At least 20 GB of free disk for the host OS, box, and inner VMs
- Internet access on the first run for the box and K3s downloads

On a fresh Ubuntu 24.04 host VM,
`sudo ./scripts/bootstrap_host.sh` installs checksum-verified official
VirtualBox 7.2.22 and Vagrant 2.4.9 packages. It refuses to run outside a VM or
without nested virtualization.

Nested guest timekeeping needs explicit configuration in this environment.
The `Vagrantfile` uses VirtualBox's minimal paravirtualization provider and
enables HPET. `common.sh` disables the unreliable nested KVM clock and persists
`no-kvmclock clocksource=hpet` in each Rocky guest's boot arguments. It also
waits up to 60 seconds when chronyd is active before first installation or a
recovery restart, and restarts an installed K3s role only when its service is
not active.

The official image uses a separate XFS boot partition, and one recovered guest
was observed with an empty `/etc/fstab`. `common.sh` mounts that partition at
`/boot`, persists exactly one canonical entry, verifies the mounted device, and
requests filesystem/device flushes for Boot Loader Specification entries. This
reduces the risk that an interrupted shutdown exposes an incomplete boot entry
to GRUB.

## Host VM on this workstation

The physical workstation currently runs VirtualBox 7.2.6. The outer VM is
`moalgafr-iot-host` (UUID `40c245df-590c-40c0-83e9-11478aaf8257`) with Ubuntu
24.04, 4 CPUs, 6144 MB RAM, and a dynamically allocated 48 GB disk. Nested
virtualization is enabled. Its SSH port is bound to `127.0.0.1:22220`.

Prolonged nested reboot/halt testing caused physical VirtualBox 7.2.6 to abort
the outer VM with a ring-0 assertion after an asynchronous flush error. Upgrade
the physical hypervisor to 7.2.22 before repeating that stress workload. The
inner host is already pinned to 7.2.22, but the recovery test does **not** prove
that 7.2.22 fixes the physical-host assertion.

Its disks and SSH key are in `/goinfre/moalgafr/iot-p1`, outside this repository.
This is scratch storage, not a durable backup. Do not keep the only copy of
source or credentials there.

From the repository root on the physical workstation:

```sh
# Start the outer VM only if it is stopped.
VBoxManage startvm moalgafr-iot-host --type headless

# Copy source after local edits; .vagrant state is not copied.
./p1/scripts/host_sync.sh

# Open a shell in the host VM.
./p1/scripts/host_ssh.sh
cd /home/iot/IOT/p1
```

Alternatively, execute a command directly:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && ./scripts/check.sh'
```

`IOT_HOST_STATE` and `IOT_HOST_SSH_PORT` override the helper's state directory
and SSH port. To create another host, run
`./p1/scripts/create_host.sh /absolute/path/to/new-state-directory` on a Linux
workstation with VirtualBox 7.2.x, `qemu-img`, `xorriso`, `curl`, and OpenSSH
tools. The helper requires at least 24 GiB free and refuses existing state or a
registered VM with the same name. Set a different `IOT_HOST_VM_NAME` and
`IOT_HOST_SSH_PORT` if retaining another host. Generated keys and disks remain
outside the repository.

## Start and verify

Inside the outer host VM:

```sh
cd /home/iot/IOT/p1
vagrant validate
vagrant up --no-parallel
./scripts/check.sh
```

Start the machines sequentially. The server must become available before the
worker joins it, and sequential startup reduces contention in the nested host.

Useful commands:

```sh
vagrant ssh moalgafrS
vagrant ssh moalgafrSW
vagrant halt moalgafrS
vagrant halt moalgafrSW
vagrant destroy -f
```

For a clean shutdown, halt the server first and then the worker before stopping
the outer VM:

```sh
vagrant halt moalgafrS
vagrant halt moalgafrSW
```

Observed shutdown latency varied widely while the nested one-vCPU server was
busy. The Vagrantfile therefore permits 300 seconds for graceful halt. Do not
power off the outer VM while an inner guest is still writing `/boot`. A direct
server-first halt completed in 31 seconds (24 seconds for the server and 7 for
the worker); worker-first also completed cleanly but took 237 seconds (7 plus
230). Routine operation uses the faster observed server-first sequence.

Inside the server, inspect the cluster with:

```sh
sudo /usr/local/bin/kubectl get nodes -o wide
```

The strict checker verifies that both VMs are running, their exact hostnames and
private addresses, their server/agent services, and exactly the two expected
Kubernetes nodes. It checks each node's readiness, control-plane label,
Kubernetes InternalIP, and Flannel endpoint. Kubernetes lowercases node names;
the guest hostnames retain the required uppercase suffixes. An unlabeled worker
normally appears with role `<none>`.

Both installers explicitly select the private interface for Flannel. Setting
only `--node-ip` is insufficient because both NAT interfaces use `10.0.2.15`.
The common provisioner also removes the unnecessary default route that Vagrant
creates on the EL10 private connection, leaving internet traffic on NAT. It runs
on every normal `vagrant up`; `--no-provision` skips that repair.

The offline checker tests need no VMs or network:

```sh
bash scripts/tests/check_test.sh
```

For an end-to-end overlay-network test, run:

```sh
./scripts/check_network.sh
```

It creates one temporary BusyBox pod on each node, pings between them in both
directions, and removes its generated namespace. The image is downloaded on the
first run; these pods are test fixtures, not Part 2 applications.

The defaults can be changed without editing files:

```sh
IOT_LOGIN=yourlogin vagrant up --no-parallel
IOT_LOGIN=yourlogin ./scripts/check.sh
```

`K3S_VERSION` and `K3S_TOKEN` can be overridden the same way. Use consistent
values for the lifetime of an existing cluster.

## Submission and lab security

Commit the source files under `p1/` to the assigned Git repository. The root
`.gitignore` excludes runtime state; do not commit VM disks or SSH keys.

This is an isolated learning environment, not a production-hardening example:
the default join token is public, guest firewalls are disabled, SELinux is
permissive, and the server kubeconfig is readable by local guest users. Keep
the private cluster network isolated and never expose its API publicly.
