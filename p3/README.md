# Part 3 — K3d and Argo CD

No Vagrant here. Run everything directly inside the project VM (Ubuntu/Debian):

1. `scripts/install_tools.sh` installs Docker Engine, `kubectl` (`v1.35.11`,
   checksum-verified), and K3d (`v5.9.0`). It is safe to re-run.
2. `scripts/setup.sh` does the cluster setup:
   - creates the K3d cluster `iot` with K3s `v1.35.10-k3s1` (the same as Parts
     1–2), mapping host port 8888 to the cluster load balancer
   - creates the `argocd` and `dev` namespaces
   - installs Argo CD `v3.6.3`
   - applies `confs/application.yaml`, which makes Argo CD deploy the app into `dev`
3. `scripts/argocd_ui.sh` port-forwards the Argo CD UI to `https://localhost:8080`.
   The user is `admin`; `setup.sh` prints the password.
4. `scripts/cleanup.sh` deletes the cluster.

**K3s vs K3d:** K3s is a lightweight Kubernetes distribution that installs as a
system service on a (virtual) machine, as in Parts 1–2. K3d runs K3s nodes
as Docker containers, so you can create and delete a whole cluster in seconds
without VMs.

## Application

The app is Wil's `wil42/playground` (port 8888, tags `v1` and `v2`). Its manifests are in
`confs/app/`: a Deployment and a `LoadBalancer` Service on port 8888. They
are copied to the **public GitHub repository
[RuhanGi/mgoltay-iot](https://github.com/RuhanGi/mgoltay-iot)** (its name
contains the team login `mgoltay`), under a `manifests/` directory. Argo CD
watches that directory with automated sync, prune, and self-heal enabled.
To change the app version, edit the public repo, not `confs/app/`.

## Status

- [x] Tools installer, cluster, namespaces, Argo CD, and the GitOps flow
  (v1, then push v2, then automatic sync, plus self-heal). Tested end to end on
  Ubuntu 24.04 against a **temporary local git server** that stood in for
  GitHub. See [../p2/VALIDATION.md](../p2/VALIDATION.md#part-3-in-the-outer-ubuntu-2404-vm).
- [x] Public GitHub repo created: `RuhanGi/mgoltay-iot`, with
  `manifests/deployment.yaml` and `manifests/service.yaml`.
- [x] `repoURL` in `confs/application.yaml` points to it. `REPO_URL=…` can
  still override it for a test.
- [x] GitOps flow with GitHub itself (2026-12-06, Windows 11 laptop, nested
  Ubuntu 24.04 VM): `setup.sh` synced the app, `curl` returned `v1`; after
  pushing `v2` to the public repo, `curl` returned `v2` with no manual step.
- [ ] Before the defense: set the public repo back to `v1` (commit and push),
  then re-run this flow on the school workstation.

## Defense flow

```sh
sudo ./scripts/install_tools.sh
./scripts/setup.sh
kubectl get ns
kubectl -n dev get pods
curl http://localhost:8888/            # {"status":"ok", "message": "v1"}

# In a clone of https://github.com/RuhanGi/mgoltay-iot:
sed -i 's/playground:v1/playground:v2/' manifests/deployment.yaml
git commit -am v2 && git push
# Argo CD polls about every 3 minutes (210 s in testing). Click Refresh in the UI
# to sync sooner.
curl http://localhost:8888/            # {"status":"ok", "message": "v2"}
```
