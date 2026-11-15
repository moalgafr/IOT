# Inception-of-Things — progress and resuming work

Status snapshot: **2026-11-15**. Subject reviewed: **IoT version 4.1**,
general guidelines, Part 1, and submission requirements.

Part 1 is implemented and previously passed live checks. No missing Part 1
technical requirement was found during the subject comparison. Parts 2 and 3
have not been implemented yet.

| Area | Status at this checkpoint |
| --- | --- |
| Part 1 — K3s and Vagrant | Implemented; live startup, graceful restart, and networking checks passed |
| Current VM state | Outer VM `moalgafr-iot-host` reports `aborted`; a fresh startup/check is pending |
| GitHub publication | Part 1 source and progress notes published on `main` in [moalgafr/IOT](https://github.com/moalgafr/IOT) |
| Part 2 — three applications | Not started |
| Part 3 — K3d and Argo CD | Not started |
| Peer evaluation | Pending |

## Part 1 requirement check

| Subject requirement | Implemented and checked |
| --- | --- |
| Project environment inside a host VM | Ubuntu host VM with nested VirtualBox and Vagrant |
| Two machines managed by Vagrant | `moalgafrS` and `moalgafrSW`, with the required uppercase hostname suffixes |
| Latest stable distribution | Rocky Linux 10.2; current stable release checked on 2026-11-15 against the [official release information](https://docs.rockylinux.org/latest/releases/) |
| Explicit distribution-published box URL | Official Rocky download URL with a pinned SHA-256 checksum |
| Recommended minimal guest resources | 1 CPU and 1024 MB RAM per machine |
| Dedicated network interfaces and addresses | Host-only interfaces: server `192.168.56.110`, worker `192.168.56.111` |
| Passwordless SSH | Vagrant-managed keys verified on both machines |
| K3s server/controller and agent | Correct services and roles; exactly two expected nodes reached `Ready` |
| Install and use kubectl | Working cluster queries and readiness checks |
| Required repository layout | `p1/Vagrantfile`, `p1/scripts/`, and `p1/confs/` |

The saved live checks also passed after a graceful halt/restart, and test pods
communicated across both nodes with no packet loss. All 31 offline regression
cases and shell/Ruby syntax checks passed. See [the validation record](p1/VALIDATION.md)
and [the Part 1 setup guide](p1/README.md) for details.

These results describe previous tests. They do not establish that the currently
aborted host has recovered. Kubernetes displays lowercase node names
(`moalgafrs`, `moalgafrsw`); the VM/OS hostnames retain the required uppercase
suffixes. An agent shown with role `<none>` is expected.

## Resume on this workstation

Run these commands from the repository root on the physical workstation.
Start the outer host only if it is not already running:

```sh
VBoxManage list runningvms
VBoxManage startvm moalgafr-iot-host --type headless
```

Wait for the host to boot, retrying the following check until it succeeds:

```sh
./p1/scripts/host_ssh.sh true
```

Then copy the Part 1 source, start its machines, and check the cluster:

```sh
./p1/scripts/host_sync.sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && vagrant status && vagrant up --no-parallel && ./scripts/check.sh'
```

Use normal `vagrant up` so the common provisioner reapplies the private-network
route fix. This is the first recovery step; recovery from an aborted host has
not been tested. If it fails, inspect the VM state and logs before recreating
machines.

Optional cross-node network verification and offline checker tests:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && ./scripts/check_network.sh'
bash p1/scripts/tests/check_test.sh
```

The outer VM's disks, SSH key, and detailed logs are in
`/goinfre/moalgafr/iot-p1`, outside Git. That scratch directory can be cleaned
by the school; Git contains the source needed to recreate the environment,
not a copy of the running VMs. See the Part 1 guide for replacement-host setup.

## Next work

1. Restart and recheck Part 1 before demonstrating it.
2. Implement Part 2 under `p2/`: one K3s server VM, three applications, host-based
   Ingress routing (`app1.com` to app1, `app2.com` to app2, other hosts to app3),
   and three replicas of app2.
3. Implement Part 3 under `p3/`: K3d, Argo CD, and a Git-driven application
   version update in the `dev` namespace.

Part 2 reuses the server name and IP from Part 1. Plan the VM naming/provider
configuration and keep the Part 1 machines halted when running Part 2 to avoid
conflicts. The current `host_sync.sh` copies only `.gitignore` and `p1/`; extend
the workflow when adding later parts.

## GitHub access

The repository is private. Sign in as `moalgafr` or another authorized user to
view it. Publication used the connected GitHub app after repository access was
enabled. Command-line Git authentication on this workstation still needs to be
configured before ordinary `git pull` or `git push` will work; the app connection
does not configure terminal credentials.

The subject requires submission to the assigned Git repository. Its separate
public GitHub repository requirement belongs to Part 3, where the repository
name must include a team member's login.
