# Part 2 and Part 3 validation (2026-11-28)

These are observed results, not guarantees. Unless a test is marked
otherwise, it ran in the same nested layout as the school workstation:
physical host → Ubuntu 24.04 outer VM → nested VirtualBox → Vagrant guests.

## Environment

- **Physical host:** Windows 10 with VirtualBox 7.2.16. Hyper-V, VBS and
  Memory integrity were off, and VirtualBox log showed native VT-x
  (`HM: VT-x w/ nested paging`).
- **Outer VM** `moalgafr-iot-host`: built from the pinned image and settings
  in `p1/scripts/create_host.sh` (Ubuntu 24.04, 4 vCPUs, 6144 MB, nested VT-x
  on). On Windows the disk was converted with `VBoxManage clonemedium` instead
  of `qemu-img`, and the seed ISO was built with pycdlib instead of `xorriso`.
  The Linux script itself was not run.
- **Inside the outer VM:** `p1/scripts/bootstrap_host.sh` installed VirtualBox
  7.2.22r175245 and Vagrant 2.4.9. The source was copied in with
  `p1/scripts/host_sync.sh`.

## Part 1 (re-checked in this environment)

| Test | Result |
| --- | --- |
| `vagrant up --no-parallel` from scratch | Succeeded in 14 min 33 s |
| `scripts/check.sh`, right after `up` | **Failed once**: SSH to `moalgafrSW` exited 255 |
| `scripts/check.sh`, 3 more runs | 3/3 passed; both nodes `Ready`, v1.35.10+k3s1 |
| `scripts/check_network.sh` | Passed, 0% loss between pods on the two nodes |
| `scripts/tests/check_test.sh` | 31/31 passed |
| `kubectl get nodes -o wide` as `vagrant` on the server | Works |
| `sudo kubectl` on the server | `command not found`: sudo's PATH lacks `/usr/local/bin`. Use plain `kubectl` |
| `kubectl` on the worker | Fails (no admin kubeconfig on an agent). Demonstrate from the server |

The cause of the single SSH failure was not found, and it did not
reproduce. If it happens during the defense, re-run the checker.

## Part 2

| Test | Result |
| --- | --- |
| `vagrant up` while Part 1 VMs are halted but still exist | **Fails**: "A VirtualBox machine with the name 'moalgafrS' already exists". Run `vagrant destroy -f` in `p1/` first |
| `vagrant up` from scratch after destroying Part 1 | Succeeded in 23 min 51 s, with no apply retries needed |
| `scripts/check.sh`, 3 runs | 3/3 passed |
| `curl -H "Host: …" 192.168.56.110` from the outer VM | app1.com → app1, app2.com → app2, other.org → app3 |
| `vagrant provision` again, without a reboot | Passed: all objects `unchanged`, `/tmp/iot-confs` holds only the 4 manifests |
| `vagrant reload`, then `check.sh` | Reload took 5 min 18 s. The check passed about 3.5 min later, once the pods had restarted |

### What `check.sh` verifies

- hostname `moalgafrS` and IP 192.168.56.110
- `k3s` active, exactly one node
- replicas app-one 1/1, app-two 3/3, app-three 1/1
- routing: `app1.com`, `app2.com`, `app3.com`, an arbitrary host, and the bare IP
- `app2.com` responses come from 3 distinct pods

### Run earlier the same day on Windows (no outer VM)

Vagrant 2.4.9 + VirtualBox 7.2.16 running directly on Windows, while Hyper-V
was still active. With 1 vCPU a `kubectl apply` timed out, which led to
2 vCPUs plus an apply retry. The fresh build and checker passed, and so did
host-side `curl` from Windows.

## Part 3 (in the outer Ubuntu 24.04 VM)

| Test | Result |
| --- | --- |
| `scripts/install_tools.sh`, fresh VM | Passed: Docker 29.10.1, kubectl v1.37.3, k3d v5.9.0 |
| `scripts/install_tools.sh`, re-run | Passed; nothing reinstalled |
| K3s version in the cluster | `v1.35.10+k3s1` (pinned image) |
| `scripts/setup.sh` with `REPO_URL` | Passed: namespaces `argocd` and `dev`, Argo CD running, app `Synced Healthy` |
| `curl localhost:8888` | `{"status":"ok", "message": "v1"}` |
| Edit `v1`→`v2` in git, commit, push | Argo CD synced by itself in 210 s; `curl` returned `"v2"` |
| Delete the deployment by hand | Argo CD recreated it (self-heal); still `v2` |
| `scripts/argocd_ui.sh` | `https://localhost:8080` returned HTTP 200 |
| `scripts/setup.sh` re-run on an existing cluster | Passed |
| `scripts/setup.sh` with the placeholder repoURL | Fails with exit 1 and a pointer to `kubectl describe` (intended) |
| `scripts/cleanup.sh` | Cluster deleted, no containers left |

**Important caveat:** no public GitHub repository exists yet. For the git
steps, Argo CD watched a temporary repo on the outer VM, served by
`git http-backend`, the same smart-HTTP protocol GitHub uses. It was
selected with `REPO_URL=…` and was test-only. The GitHub URL itself is not
tested.
