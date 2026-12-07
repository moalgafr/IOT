# Bonus — Part 3 with a local GitLab

The Part 3 lab (K3d, Argo CD, the `wil42/playground` app in `dev`), but Argo CD
reads the app's manifests from a **GitLab running inside the cluster**, in
namespace `gitlab`, instead of GitHub. Everything is in this folder: it has
its own K3d cluster (`bonus`) and never uses `p3/`.

## Pieces

| Namespace | What | Why |
| --- | --- | --- |
| `gitlab` | GitLab CE `19.6.2` (official `gitlab/gitlab-ce` image, latest release when written) | The Git server that replaces GitHub |
| `argocd` | Argo CD `v3.6.3` | Watches the GitLab project and applies it to `dev` |
| `dev` | `wil42/playground` (`v1` / `v2`, port 8888) | The application |

GitLab runs as **one pod** using GitLab's all-in-one "Omnibus" image, which
bundles the web app (Puma), background jobs (Sidekiq), PostgreSQL, Redis,
Gitaly (repository storage) and nginx. We chose it over the official GitLab
Helm chart, which splits GitLab into about ten pods and needs roughly 8–10 GB
of RAM. The Omnibus image runs in the same 6 GB VM as Part 3. Settings for
`gitlab.rb` are passed in the `GITLAB_OMNIBUS_CONFIG` variable
([confs/gitlab.yaml](confs/gitlab.yaml)): one Puma process, 10 Sidekiq
threads, and monitoring, container registry and KAS turned off.

GitLab's data is on two persistent volumes (K3s's built-in `local-path`
storage), so projects survive `k3d cluster stop` / `start`. They are deleted
with the cluster.

## Addresses

```
Windows browser ──ssh tunnel──► VM localhost:8181 ──k3d load balancer──► Service gitlab:8181 ──► pod :80
Argo CD (in cluster) ────────────────────────────► gitlab.gitlab.svc.cluster.local:8181 ─────► pod :80
```

| From | GitLab | App | Argo CD UI |
| --- | --- | --- | --- |
| The VM | `http://localhost:8181` | `http://localhost:8888` | `./scripts/argocd_ui.sh`, then `https://localhost:8080` |
| Windows | `ssh -p 22220 -L 8181:localhost:8181 -L 8080:localhost:8080 iot@127.0.0.1`, then the same URLs | — | — |
| Inside the cluster | `http://gitlab.gitlab.svc.cluster.local:8181` | — | — |

`<service>.<namespace>.svc.cluster.local` is Kubernetes' internal DNS name for
a Service. GitLab's `external_url` is `http://localhost:8181`, which is the
address shown in its clone links.

## Resources

Measured on the 6 GB, 4 vCPU Ubuntu VM: the whole Part 3 lab uses about
1.75 GB. GitLab needs about 2.5–3 GB once running (its request is 2 GiB and its
limit 4 GiB). The image takes 5.5 GB in Docker, plus the same again inside the
cluster. Plan for about 15 GB of free disk. Only one lab runs at a time,
because both use port 8888.

Measured on 2026-12-07 (Windows 11 laptop, nested Ubuntu VM, image already
downloaded): `setup.sh` on a fresh cluster took **6 min 42 s**: about 2 min to
load the image into the cluster, then about 4.5 min for GitLab's first boot
(database creation). Once the project exists, v1 deploys in about 20 s, and v2
a few seconds after a refresh. Running at the same time: 1.7 GB of RAM still
available, swap almost unused.

`setup.sh` waits until GitLab's sign-in page actually loads. The image's own
`gitlab-healthcheck` was not used for this: it reports healthy before the first
boot has configured GitLab.

On a new machine, download the image before the defense
(`docker pull gitlab/gitlab-ce:19.6.2-ce.0`, about 1.4 GB). `setup.sh` loads
it from Docker into the cluster.

## Questions to expect

- **Why Omnibus and not the Helm chart?** The chart runs about ten pods and
  needs 8–10 GB of RAM; Omnibus fits in the same 6 GB VM. The subject allows
  Helm but does not require it.
- **How does Argo CD reach GitLab?** Through Kubernetes DNS:
  `gitlab.gitlab.svc.cluster.local:8181` is the `gitlab` Service in namespace
  `gitlab`. Humans use `localhost:8181`, which is the same Service via the
  K3d load balancer.
- **Why is the project public?** So Argo CD can read it without credentials.
  A private project would need a GitLab access token, stored in a repository
  Secret in Argo CD.
- **What changed compared to Part 3?** Only where the manifests live:
  `repoURL` points to GitLab instead of GitHub. The app, the namespaces and
  Argo CD itself are the same.
- **What happens on `git push`?** Argo CD polls the repository (about every
  3 minutes, or immediately after a refresh), sees a new commit, compares it
  with the cluster, and applies the difference. Nobody runs `kubectl apply`.

## Run it

Inside the VM, from this folder:

```sh
k3d cluster stop iot              # Part 3 off (restart it later with p3/scripts/setup.sh)
sudo ./scripts/install_tools.sh   # Docker, kubectl, k3d (safe to re-run)
./scripts/setup.sh                # cluster "bonus", Argo CD, GitLab; prints both passwords
```

Then, in GitLab (`http://localhost:8181`, user `root`):

1. On first login, GitLab shows a "Create your first project" wizard. Click
   **Skip**: it puts the project in a group and cannot make it Public.
2. **New project → Create blank project**, name `mgoltay-iot`, visibility
   **Public**, so Argo CD can read it without credentials. Leave "Initialize
   repository with a README" checked, so the clone is not empty.
3. Push the app's manifests:

   ```sh
   rm -rf /tmp/mgoltay-iot           # a clone left from an earlier run
   git clone http://localhost:8181/root/mgoltay-iot.git /tmp/mgoltay-iot
   cd /tmp/mgoltay-iot
   mkdir -p manifests && cp ~/IOT/bonus/confs/app/*.yaml manifests/
   git add manifests && git commit -m v1 && git push   # user root + password
   ```

4. Connect Argo CD and wait for the sync:

   ```sh
   cd ~/IOT/bonus && ./scripts/deploy_app.sh
   curl http://localhost:8888/       # {"status":"ok", "message": "v1"}
   ```

   With another project name, run
   `REPO_URL=http://gitlab.gitlab.svc.cluster.local:8181/root/<name>.git ./scripts/deploy_app.sh`.

## v1 → v2 through GitLab

```sh
cd /tmp/mgoltay-iot
sed -i 's/playground:v1/playground:v2/' manifests/deployment.yaml
git commit -am v2 && git push
# Argo CD polls about every 3 minutes. To check now, click Refresh in its UI or run:
kubectl -n argocd annotate application wil-playground argocd.argoproj.io/refresh=normal --overwrite
kubectl -n dev get pods -w        # a new pod (new hash) replaces the old one
curl http://localhost:8888/       # {"status":"ok", "message": "v2"}
```

The new pod starts before the old one stops, so the app never goes down. The
old pod briefly shows `Error` while it is being removed. That is normal: Wil's
app exits with a non-zero code when Kubernetes stops it.

## Stop, restart, remove

```sh
k3d cluster stop bonus            # keeps GitLab's data
./scripts/setup.sh                # restart (re-running it is safe)
./scripts/cleanup.sh              # delete the bonus cluster and its data
```

Back to Part 3 (GitHub): `k3d cluster stop bonus`, then `~/IOT/p3/scripts/setup.sh`.
