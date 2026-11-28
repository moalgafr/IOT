# Part 2 and Part 3 validation (2026-11-28)

These are observed results, not guarantees. Unless a test is marked
otherwise, it ran in the same nested layout as the school workstation:
physical host → Ubuntu 24.04 outer VM → nested VirtualBox → Vagrant guests.

**Evidence:** most results come from saved logs. Rows marked † were only seen
in the interactive console and were not saved to a log file. An independent
review compared these claims with the logs and the corrections were made.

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
| `scripts/check.sh`, right after `up` † | **Failed once**: SSH to `moalgafrSW` exited 255 |
| `scripts/check.sh`, 3 more runs | 3/3 passed; both nodes `Ready`, v1.35.10+k3s1 |
| `scripts/check_network.sh` † | Passed, 0% loss between pods on the two nodes |
| `scripts/tests/check_test.sh` † | 31/31 passed |
| `kubectl get nodes -o wide` as `vagrant` on the server † | Works |
| `sudo kubectl` on the server † | `command not found`: sudo's PATH lacks `/usr/local/bin`. Use plain `kubectl` |
| `kubectl` on the worker † | Fails (no admin kubeconfig on an agent). Demonstrate from the server |

The cause of the single SSH failure was not found, and it did not
reproduce. If it happens during the defense, re-run the checker.

## Part 2

| Test | Result |
| --- | --- |
| `vagrant up` while Part 1 VMs are halted but still exist † | **Fails**: "A VirtualBox machine with the name 'moalgafrS' already exists". Run `vagrant destroy -f` in `p1/` first |
| `vagrant up` from scratch after destroying Part 1 | Succeeded in 23 min 51 s, with no apply retries needed |
| `scripts/check.sh`, 3 runs | 3/3 passed |
| `curl -H "Host: …" 192.168.56.110` from the outer VM † | app1.com → app1, app2.com → app2, other.org → app3 |
| `vagrant provision` again, without a reboot | Passed: all objects `unchanged`. The Ingress wait hit one transient `curl` timeout and then succeeded. `/tmp/iot-confs` held only the 4 manifests † |
| `vagrant reload`, then `check.sh` (retried every 15 s) | Reload took 5 min 18 s. The check passed on attempt 14, within about 6 min of the reload finishing (from log file times) |

### What `check.sh` verifies

- hostname `moalgafrS` and IP 192.168.56.110
- `k3s` active, exactly one node
- replicas app-one 1/1, app-two 3/3, app-three 1/1
- routing: `app1.com`, `app2.com`, `app3.com`, an arbitrary host, and the bare IP
- `app2.com` responses come from at least 2 distinct pods (3 were seen in every run)

### Run earlier the same day on Windows (no outer VM)

Vagrant 2.4.9 + VirtualBox 7.2.16 running directly on Windows, while Hyper-V
was still active. With 1 vCPU a `kubectl apply` timed out, which led to
2 vCPUs plus an apply retry. The fresh build and checker passed, and so did
host-side `curl` from Windows.

## Part 3 (in the outer Ubuntu 24.04 VM)

Final run, after the fixes from the cross-check (setup.sh now trusts Argo CD's
own status, and kubectl is pinned to the 1.35 line):

| Test | Result |
| --- | --- |
| `scripts/install_tools.sh`, fresh VM | Passed: Docker 29.10.1, k3d v5.9.0 |
| `scripts/install_tools.sh`, re-run after changing the pin | kubectl replaced by `v1.35.11` |
| Versions | kubectl client `v1.35.11`, server `v1.35.10+k3s1` (pinned image), within the ±1 skew |
| `scripts/setup.sh` with `REPO_URL` | Passed: namespaces `argocd` and `dev`, app `Synced Healthy` |
| `curl localhost:8888` | `{"status":"ok", "message": "v1"}` |
| Edit `v1`→`v2` in git, commit, push | Argo CD synced by itself in 195 s (210 s in the earlier run); `curl` returned `"v2"` |
| Delete the deployment by hand | Argo CD recreated it (self-heal); still `v2` |
| `scripts/argocd_ui.sh` | `https://localhost:8080` returned HTTP 200 |
| `k3d cluster stop`, then `setup.sh` | Cluster restarted; passed, app still `v2` |
| `setup.sh` re-run **without** `REPO_URL` (placeholder) | Failed as intended: exit 1 after 642 s, status `Unknown`. The earlier version wrongly passed here, misled by stale status |
| `scripts/cleanup.sh` | Exit 0: no k3d containers left, `k3d-iot` context removed from kubeconfig |
| `REPO_URL` containing `&`, `\|`, `\` | Substituted literally (run on Linux) |

**Important caveat:** no public GitHub repository exists yet. For the git
steps, Argo CD watched a temporary repo on the outer VM, served by
`git http-backend`, the same smart-HTTP protocol GitHub uses. It was
selected with `REPO_URL=…` and was test-only. The GitHub URL itself is not
tested.
