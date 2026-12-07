# Inception-of-Things — progress and resuming work

Status snapshot: **2026-11-25**. Subject reviewed: **IoT version 4.1**,
general guidelines, Part 1, and submission requirements.

Part 1's source environment was rebuilt from scratch. After a later physical
hypervisor failure during stress testing, its server disk was recovered into a
new VDI and the running cluster was revalidated.

**2026-11-28:** Parts 1–3 were validated in a nested outer-VM setup like
the school's; see [p2/VALIDATION.md](p2/VALIDATION.md). Part 2 is complete.
Part 3's GitOps flow was tested against a temporary local git server.

**2026-12-06:** Part 3's public GitHub repo now exists:
[RuhanGi/mgoltay-iot](https://github.com/RuhanGi/mgoltay-iot). The v1 to v2
update was validated against it (see [p3/README.md](p3/README.md)).

| Area | Status at this checkpoint |
| --- | --- |
| Part 1 — K3s and Vagrant | Rebuilt and recovered; strict and overlay checks pass |
| Current VM state | School workstation: as of 2026-11-25, see below. A second test bench (Windows PC, 2026-11-28) holds its own outer VM; there, Part 1 was destroyed to run Part 2 |
| GitHub repository | Part 1 source and validation records: [moalgafr/IOT](https://github.com/moalgafr/IOT), branch `main` |
| Part 2 — three applications | Done; validated nested and on Windows ([record](p2/VALIDATION.md)) |
| Part 3 — K3d and Argo CD | Validated end to end with the public repo [RuhanGi/mgoltay-iot](https://github.com/RuhanGi/mgoltay-iot) (2026-12-06) |
| Bonus — local GitLab | GitLab CE 19.6.2 in namespace `gitlab`, in its own K3d cluster `bonus`; v1 to v2 validated through it from a fresh cluster (2026-12-07). See [bonus/README.md](bonus/README.md) |
| Peer evaluation | Pending |

## Part 1 requirement check

| Subject requirement | Implemented and checked |
| --- | --- |
| Project environment inside a host VM | Ubuntu host VM with nested VirtualBox and Vagrant |
| Two machines managed by Vagrant | `moalgafrS` and `moalgafrSW`, with the required uppercase hostname suffixes |
| Latest stable distribution | Rocky Linux 10.3, from the official Rocky download site |
| Explicit distribution-published box URL | Official Rocky box URL with a pinned SHA-256 checksum |
| Recommended minimal guest resources | 1 CPU and 1024 MB RAM per machine |
| Dedicated network interfaces and addresses | Server `192.168.56.110`, worker `192.168.56.111` |
| Passwordless SSH | Vagrant-managed keys connect to both machines |
| K3s server/controller and agent | K3s `v1.35.10+k3s1`; exactly two expected nodes are `Ready` |
| Install and use kubectl | Cluster queries and readiness checks pass |
| Required repository layout | `p1/Vagrantfile`, `p1/scripts/`, and `p1/confs/` |

Kubernetes displays lowercase node names (`moalgafrs`, `moalgafrsw`); the
VM/OS hostnames retain their required uppercase suffixes. An agent shown with
role `<none>` is expected. All 31 offline regression cases and shell/Ruby syntax
checks pass. The rebuilt cluster's cross-node overlay-network test also passed
in both directions with no packet loss and removed its temporary namespace.
See [the validation record](p1/VALIDATION.md) and [the Part 1 setup
guide](p1/README.md).

## Use the rebuilt environment

The school workstation (as of 2026-11-25) runs VirtualBox 7.2.6. Its outer VM is
`moalgafr-iot-host` (UUID `40c245df-590c-40c0-83e9-11478aaf8257`). Inside that
Ubuntu VM, the pinned tools are VirtualBox 7.2.22 and Vagrant 2.4.9.

Prolonged nested halt/reboot testing exposed an instability in the physical
VirtualBox 7.2.6 host: it aborted the outer VM with a ring-0 assertion after an
asynchronous disk-flush error. Upgrade the **physical** hypervisor to 7.2.22
before repeating that stress workload. This is a precaution based on the
observed 7.2.6 failure, not proof that 7.2.22 fixes that assertion.

Run these commands from the repository root on the physical workstation:

```sh
# Start the outer host only if it is stopped.
VBoxManage startvm moalgafr-iot-host --type headless
./p1/scripts/host_ssh.sh true

# Copy current source, then start and check the inner machines sequentially.
./p1/scripts/host_sync.sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && vagrant up --no-parallel && ./scripts/check.sh'
```

Optional cross-node network verification and offline checker tests:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && ./scripts/check_network.sh'
bash p1/scripts/tests/check_test.sh
```

For a clean shutdown, stop the server and worker sequentially before stopping
the outer VM. Observed nested shutdown latency varied widely under load, so the
Vagrant configuration allows up to 300 seconds for a graceful halt:

```sh
./p1/scripts/host_ssh.sh 'cd /home/iot/IOT/p1 && vagrant halt moalgafrS && vagrant halt moalgafrSW'
./p1/scripts/host_ssh.sh 'sudo shutdown -h now'
```

The outer VM's disks and SSH key are in `/goinfre/moalgafr/iot-p1`, outside
Git. This is scratch storage and can be cleaned by the school. Git contains the
source needed to recreate the environment, not a backup of the running VMs.

## Next work

1. On the school workstation, re-run Parts 1–3 once before the defense
   (`./p1/scripts/host_sync.sh` now also copies `p2/` and `p3/`). They already
   passed in an equivalent nested setup on another PC (see
   [p2/VALIDATION.md](p2/VALIDATION.md)), but not on the school machine.
2. Before the defense, set the public repo
   [RuhanGi/mgoltay-iot](https://github.com/RuhanGi/mgoltay-iot) back to `v1`
   (commit and push), so the v1 to v2 update can be shown live.
3. Bonus, on the school workstation: run `docker pull gitlab/gitlab-ce:19.6.2-ce.0`
   once in the outer VM, then do one full run of [bonus/README.md](bonus/README.md).
   Part 3 and the bonus both use port 8888: stop one cluster before starting
   the other (`k3d cluster stop iot` or `k3d cluster stop bonus`).

Part 2 reuses the server name and IP from Part 1. Run `vagrant destroy -f` in
`p1/` before `vagrant up` in `p2/`. Halting is not enough, because VirtualBox
rejects a second VM named `moalgafrS` (tested). `.gitattributes` forces LF line endings
on scripts, the Vagrantfile, and YAML, so a Windows checkout cannot break them on Linux.

## GitHub access

The repository is private. Sign in as `moalgafr` or another authorized user to
view it. Git operations require authentication as an authorized repository user.

The subject requires submission to the assigned Git repository. Its separate
public GitHub repository requirement belongs to Part 3, where the repository
name must include a team member's login: that repository is
[RuhanGi/mgoltay-iot](https://github.com/RuhanGi/mgoltay-iot).
