# Part 3 — K3d and Argo CD (in progress)

No Vagrant here. Run everything directly inside the project VM (Ubuntu/Debian):

1. `scripts/install_tools.sh` installs Docker Engine, `kubectl` (`v1.37.3`,
   checksum-verified), and K3d (`v5.9.0`). It is safe to re-run.
2. `scripts/setup.sh` does the cluster setup:
   - creates the K3d cluster `iot`, mapping host port 8888 to the cluster load balancer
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

- [x] Tool installer, cluster + Argo CD setup, namespaces. Validated on
  Ubuntu 24.04: all Argo CD pods Running, and `curl localhost:8888` returned
  `{"status":"ok", "message": "v1"}`. In that test the app manifests were
  applied directly because the GitHub repo did not exist yet.
- [ ] Create the public GitHub repo, push `confs/app/*` to its `manifests/`
  directory, and set `repoURL` in `confs/application.yaml`.
- [ ] Validate the GitOps flow: change `v1` to `v2` in the repo, push, and
  confirm that Argo CD syncs and `curl localhost:8888` returns `v2`.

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
# Argo CD polls about every 3 minutes (click Refresh in the UI to sync sooner).
curl http://localhost:8888/            # {"status":"ok", "message": "v2"}
```
