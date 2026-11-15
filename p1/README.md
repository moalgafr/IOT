# Part 1 — K3s and Vagrant

See [VALIDATION.md](VALIDATION.md) for the recorded live checks and submission status.

This environment creates two Rocky Linux 10.2 virtual machines:

| VM | Role | Private IP | Resources |
| --- | --- | --- | --- |
| `moalgafrS` | K3s server/controller | `192.168.56.110` | 1 CPU, 1024 MB |
| `moalgafrSW` | K3s agent/worker | `192.168.56.111` | 1 CPU, 1024 MB |

The box is pinned to an official Rocky Linux download and verified with its
SHA-256 checksum. Vagrant manages passwordless SSH keys for both machines.
K3s is pinned to `v1.35.10+k3s1`, which passed the initial two-node test using
1024 MB per node. The subject strongly recommends minimal resources; 1 GB is
not a mandatory limit. Optional Part 1 workloads are disabled to reduce memory
usage; cluster DNS remains enabled. The subject's latest-stable requirement
applies to the Linux distribution, not to the K3s version.

## Host requirements

- A Linux host **virtual machine**, as required by the general guidelines
- Nested hardware virtualization exposed to that VM (`vmx` or `svm` CPU flag)
- VirtualBox 7.2.6 and Vagrant 2.4.9 installed **inside that VM** (tested versions)
- Enough disk for the host OS, downloaded box, and both inner VMs (allow at
  least 20 GB free for this setup, with additional space for Parts 2 and 3)
- Internet access on the first run (box and K3s downloads)

Ubuntu's VirtualBox 7.0.16 masked FMA/F16C CPU features in our nested test,
causing the Rocky guest to panic before SSH. The official 7.2.6 build exposed
those features and booted the same image successfully. Use the tested bootstrap
instead of assuming the distribution's older VirtualBox package will work.

The Vagrantfile also explicitly selects VirtualBox's `kvm` paravirtualization
interface, its [recommended Linux clock interface](https://docs.oracle.com/en/virtualization/virtualbox/7.2/user/working-with-vms.html).
This does not replace VirtualBox with the KVM hypervisor. The imported box's
legacy setting disabled this interface and produced severe clock drift during
our nested test. `common.sh` selects `kvm-clock` when available and persists
that choice in the guest boot arguments, because Rocky can otherwise switch
back to TSC after detecting the KVM interface.

The outer host VM needs resources for its own OS plus both inner machines.
The 1 CPU / 1024 MB settings in `Vagrantfile` apply to each inner machine.
Do not store the only copy of your source or credentials in scratch storage.

On a fresh Ubuntu 24.04 host VM, `sudo ./scripts/bootstrap_host.sh` installs
checksum-verified official VirtualBox 7.2.6 and Vagrant 2.4.9 packages.
It refuses to run outside
a VM or without nested virtualization. Administrative access is needed inside
the host VM, not necessarily on the physical computer.

## Host VM on this workstation

The separate VirtualBox machine `moalgafr-iot-host` uses Ubuntu 24.04, 4 CPUs,
6144 MB RAM, and a dynamically allocated 48 GB disk. Nested virtualization is
enabled. Its disks and SSH key are in `/goinfre/moalgafr/iot-p1`, outside this
repository. This is local scratch storage, not a durable backup: school cleanup
may remove it. The host's SSH port is bound to `127.0.0.1:22220`, not the LAN.

From the repository root on the physical computer:

```sh
# Only if the outer VM is stopped:
VBoxManage startvm moalgafr-iot-host --type headless

# Copy source after making changes in this IDE (does not copy .vagrant):
./p1/scripts/host_sync.sh

# Open the host VM's shell:
./p1/scripts/host_ssh.sh
# Then inside it:
cd /home/iot/IOT/p1
```

Alternatively, execute a command directly:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && ./scripts/check.sh'
```

`IOT_HOST_STATE` and `IOT_HOST_SSH_PORT` override the helper's key directory
and SSH port. To create a replacement, run
`./p1/scripts/create_host.sh /absolute/path/to/new-state-directory` on a Linux
workstation with VirtualBox 7.2.x, `qemu-img`, `xorriso`, `curl`, and OpenSSH tools.
The script needs at least 24 GiB free, refuses existing state or a registered VM
with the same name, and prints the next connection/bootstrap commands.
If retaining the old VM, choose a different `IOT_HOST_VM_NAME` and
`IOT_HOST_SSH_PORT` for the new one. Templates are in `p1/confs`; generated keys
and disks stay outside the repository. Alternatively, configure a host VM
manually and run `bootstrap_host.sh` inside it. The original host cloud image came from
[Ubuntu's official release images](https://cloud-images.ubuntu.com/releases/noble/release/)
and its checksum manifest was verified against Ubuntu's signing key.

To stop this setup cleanly, halt the inner machines before shutting down the
outer VM:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && vagrant halt'
./p1/scripts/host_ssh.sh 'sudo shutdown -h now'
```

## Start and verify

```sh
cd p1
vagrant validate
vagrant up --no-parallel
./scripts/check.sh
```

Useful commands:

```sh
vagrant ssh moalgafrS
vagrant ssh moalgafrSW
vagrant halt
vagrant destroy -f
```

Inside the server, inspect the cluster with:

```sh
sudo /usr/local/bin/kubectl get nodes -o wide
```

The check script verifies that both VMs are running, their exact hostnames and
private addresses, their server/agent services, and exactly the two expected
Kubernetes nodes. It checks each named node for readiness so a missing worker
cannot be mistaken for a healthy cluster. The server must have the control-plane
label; an unlabeled worker normally appears with role `<none>`.

Both installers explicitly select the private interface for Flannel (the pod
network). Setting `--node-ip` alone is not sufficient: the default NAT interfaces
both have `10.0.2.15`. The checker therefore also validates each node's Kubernetes
InternalIP and Flannel endpoint against its assigned `192.168.56.x` address.

Vagrant 2.4.9 recreates the EL10 private connection with an unnecessary default
gateway. The common provisioner runs on normal startups to clear that gateway;
internet traffic should use the NAT adapter. `--no-provision` deliberately skips
this cleanup. In our restart test, NAT still had the preferred route metric.

For a restart check, run `vagrant halt`, `vagrant up --no-provision`, then
`./scripts/check.sh` again. A successful initial provisioning alone does not
prove the cluster will survive a restart.

The checker also has offline regression tests (no VMs or network required):

```sh
bash scripts/tests/check_test.sh
```

For an optional end-to-end overlay-network test, run
`./scripts/check_network.sh` inside the host VM. It temporarily creates one
small BusyBox pod on each node, pings between them in both directions, and
removes its own generated namespace. This requires an image download on the
first run; these pods are test fixtures, not Part 2 applications.

The defaults can be changed without editing files. For example, another team
member can use their login while preserving the required `S`/`SW` suffixes:

```sh
IOT_LOGIN=yourlogin vagrant up
IOT_LOGIN=yourlogin ./scripts/check.sh
```

`K3S_VERSION` and `K3S_TOKEN` can be overridden in the same way. Use the same
values for the whole lifetime of an existing cluster.

## Submission and lab security

Commit the source files under `p1/` to your assigned Git repository. The root
`.gitignore` excludes Vagrant runtime state; do not commit VM disks or SSH keys.
Initializing a local repository is not the same as submitting it: configure
your assigned remote and push when ready.

This is an isolated learning environment, not a production-hardening example:
the default join token is public, guest firewalls are disabled, SELinux is
permissive, and the server kubeconfig is readable by local guest users. Keep
the private cluster network isolated and never expose its API publicly.
