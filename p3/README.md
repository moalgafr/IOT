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
must be pushed to a **public GitHub repository whose name contains a team
member's login**, under a `manifests/` directory. Argo CD watches that
directory with automated sync, prune, and self-heal enabled.

## Status

- [x] Tools installer, cluster, namespaces, Argo CD, and the GitOps flow
  (v1, then push v2, then automatic sync, plus self-heal). Tested end to end on
  Ubuntu 24.04 against a **temporary local git server** that stood in for
  GitHub. See [../p2/VALIDATION.md](../p2/VALIDATION.md#part-3-in-the-outer-ubuntu-2404-vm).
- [ ] Create the public GitHub repo (its name must contain a team login) and
  push `confs/app/*.yaml` into a `manifests/` directory there.
- [ ] Put that repo's URL in `confs/application.yaml` (`repoURL`), or pass
  `REPO_URL=https://github.com/<user>/<repo>.git ./scripts/setup.sh`.
  With the placeholder, `setup.sh` intentionally fails after about 10 minutes.

## Defense flow (once the repo is set)

```sh
sudo ./scripts/install_tools.sh
./scripts/setup.sh
kubectl get ns
kubectl -n dev get pods
curl http://localhost:8888/            # {"status":"ok", "message": "v1"}

# In the public repo clone:
sed -i 's/playground:v1/playground:v2/' manifests/deployment.yaml
git commit -am v2 && git push
# Argo CD polls about every 3 minutes (210 s in testing). Click Refresh in the UI
# to sync sooner.
curl http://localhost:8888/            # {"status":"ok", "message": "v2"}
```
