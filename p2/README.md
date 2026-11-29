# Part 2 — K3s and three simple applications

One Rocky Linux 10.3 VM runs a K3s server. Three web applications are routed
by the HTTP `Host` header through K3s' bundled Traefik Ingress controller:

| Request to `192.168.56.110` | Served by | Replicas |
| --- | --- | --- |
| `Host: app1.com` | `app-one` | 1 |
| `Host: app2.com` | `app-two` | 3 |
| any other host (or the bare IP) | `app-three` | 1 |

| VM | Role | Private IP | Resources |
| --- | --- | --- | --- |
| `moalgafrS` | K3s server | `192.168.56.110` | 2 vCPUs, 2048 MB |

The box is the same official Rocky 10.3 box as Part 1: `box_url` points to
`download.rockylinux.org`, and its SHA-256 checksum is pinned. Each app uses
the `paulbouwer/hello-kubernetes:1.11.0` image with a different `MESSAGE`. The
page shows `Hello from appN.` and the name of the pod that served it.

## Layout

```
p2/
├── Vagrantfile
├── confs/
│   ├── app-one.yaml     Deployment + Service (1 replica)
│   ├── app-two.yaml     Deployment + Service (3 replicas)
│   ├── app-three.yaml   Deployment + Service (1 replica, default)
│   └── ingress.yaml     Host rules app1.com, app2.com, and a host-less catch-all
└── scripts/
    ├── common.sh          Guest preparation shared with Part 1
    ├── install_server.sh  K3s server with Traefik + ServiceLB enabled
    ├── deploy_apps.sh     Applies confs/ and waits until routing works
    └── check.sh           End-to-end verification run from the Vagrant host
```

## Run

Part 2 reuses Part 1's server name and IP. **Destroy the Part 1 VMs first**
(`cd ../p1 && vagrant destroy -f`). Halting is not enough. VirtualBox
refuses to register a second VM named `moalgafrS` ("A VirtualBox machine with
the name 'moalgafrS' already exists"); this was tested on 2026-11-28. The name
is kept because the subject requires login + `S` for this machine.

```sh
cd p2
vagrant up
./scripts/check.sh
```

`vagrant up` installs K3s, waits for Traefik, applies the manifests, and waits
until `app1.com` answers through the Ingress. `check.sh` verifies:
- the hostname and IP
- that the K3s service is active
- that there is exactly one node
- replica counts 1/3/1
- routing for `app1.com`, `app2.com`, `app3.com`, an arbitrary host, and the bare IP
- that `app2.com` traffic is spread across several replicas

## Defense commands

From the Vagrant host (the address is reachable over the host-only network):

```sh
curl -H "Host: app1.com" http://192.168.56.110/
curl -H "Host: app2.com" http://192.168.56.110/
curl http://192.168.56.110/              # -> app3
```

Inside the VM (`vagrant ssh moalgafrS`), `kubectl` and the `k` alias work
without sudo:

```sh
k get nodes -o wide
k get all
k get ingress
k describe ingress apps-ingress
```

To check in a browser, add `192.168.56.110 app1.com app2.com` to the host's
`/etc/hosts`, then open `http://app1.com`, `http://app2.com`, and
`http://192.168.56.110`.

## Notes

- Traefik's Service is `LoadBalancer`. K3s ServiceLB exposes it on ports 80
  and 443 of the node address, so `--disable traefik/servicelb` (used in
  Part 1 to save memory) is **not** set here.
- `IOT_LOGIN=yourlogin vagrant up` changes the VM name. Use the same variable
  with `check.sh`.
- Like Part 1, this is an isolated lab: SELinux is permissive, firewalld is off,
  and the kubeconfig is world-readable inside the guest.
