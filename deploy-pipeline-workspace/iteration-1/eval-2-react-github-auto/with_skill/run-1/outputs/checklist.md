# Go-live checklist — webapp (React/Vite, GitHub -> 198.51.100.5)

Generated files, all repo-relative:

- `.github/workflows/deploy.yml` — build (GHCR) -> deploy on every push to `main`, no test stage, auto (no manual approval)
- `Dockerfile` — Node 20 build -> nginx:1.27-alpine serve
- `nginx.conf` — baked into the app image (SPA static + cache headers only)
- `docker-compose.yml` — runs on the VM, binds the container to `127.0.0.1:8081`
- `deploy/deploy.sh` — pull, up, health check, rollback to last good SHA, prune to 5 images
- `deploy/nginx-webapp.conf` — VM-level nginx site for `app.example.com`: proxies `/` to the
  container (8081) and `/api/` to the existing backend (127.0.0.1:8080)
- `setup-vm.sh` — installs docker, nginx, certbot, ufw + baseline ssh hardening
- `.env.example` — copy to real `.env` on the VM (no runtime vars needed today)

## 0. Fill in the OWNER placeholder

`docker-compose.yml` and `deploy/deploy.sh` both use `ghcr.io/OWNER/webapp`. Replace `OWNER`
with your actual GitHub org/username, **lowercase** (GHCR rejects uppercase paths), in both
files before the first deploy.

## 1. CI secrets & variables (GitHub -> Settings -> Secrets and variables -> Actions)

**Secrets** (masked):
- `SSH_PRIVATE_KEY` — private half of the deploy keypair (see step 2)
- `SSH_KNOWN_HOSTS` — output of `ssh-keyscan -p 22 198.51.100.5`

**Variables** (repo or `production` environment):
- `VM_HOST` = `198.51.100.5`
- `SSH_USER` = `ubuntu`
- `SSH_PORT` = `22`
- `DEPLOY_PATH` = `/opt/webapp`
- `API_URL` = `/api` (same-origin build arg — see note below)

`GITHUB_TOKEN` needs no setup; it's automatic and already scoped for the GHCR push in the
workflow (`packages: write`).

## 2. Deploy SSH keypair

```
ssh-keygen -t ed25519 -f deploy_key -C "ci-deploy" -N ""
```
- Private key (`deploy_key`) -> GitHub secret `SSH_PRIVATE_KEY`
- Public key (`deploy_key.pub`) -> append to `ubuntu`'s `~/.ssh/authorized_keys` on the VM
  (there's a commented line for this in `setup-vm.sh`)
- Pin the host key: `ssh-keyscan -p 22 198.51.100.5` -> paste output into `SSH_KNOWN_HOSTS`.
  Never set `StrictHostKeyChecking=no` — it defeats the point of pinning.

## 3. Registry pull credential on the VM

One-time only (credentials persist in `~/.docker/config.json`, the pipeline never re-sends them):
```
docker login ghcr.io -u <your-github-username> -p <PAT with read:packages scope>
```
If the GHCR package is created private on first push, either make it public or make sure this
PAT's account has read access to it.

## 4. Create the real `.env` on the VM

```
scp -P 22 .env.example ubuntu@198.51.100.5:/opt/webapp/.env
ssh -p 22 ubuntu@198.51.100.5 "chmod 600 /opt/webapp/.env"
```

## 5. Run `setup-vm.sh`, point DNS, get TLS

1. Copy `setup-vm.sh` to the VM and run as root: `bash setup-vm.sh`.
2. Copy `deploy/nginx-webapp.conf` to `/etc/nginx/sites-available/webapp` on the VM, then:
   ```
   ln -sf /etc/nginx/sites-available/webapp /etc/nginx/sites-enabled/
   nginx -t && systemctl reload nginx
   ```
3. Point the `app.example.com` DNS A record at `198.51.100.5`.
4. Once DNS resolves: `certbot --nginx -d app.example.com` (installed by `setup-vm.sh`).
   Verify auto-renew: `certbot renew --dry-run`.

## 6. Branch protection

Protect `main` in GitHub (required for the `production` environment reference in the workflow
to mean anything). This deploy is **auto** (push to `main` -> live, no approval gate) per the
request — if you want a manual gate later, add required reviewers under
Settings -> Environments -> production.

## Notes

- **Same-origin API, no CORS**: the frontend is built with `VITE_API_URL=/api` and the VM's
  nginx proxies `/api/` to the existing backend on `127.0.0.1:8080`. Since everything is
  same-origin through nginx, no CORS configuration is needed on the backend.
- **Backend on :8080 is untouched by this pipeline** — it's assumed to already be running on
  the VM; this setup only adds the frontend container + the nginx site in front of both.
- **Image retention**: `deploy/deploy.sh` keeps the newest 5 tagged images and prunes older
  ones after every successful deploy (never a blanket `docker image prune -a`).
- **Rollback**: if the post-deploy health check against `http://127.0.0.1:8081/` fails,
  `deploy.sh` automatically redeploys the last known-good SHA and exits non-zero so the GitHub
  Actions run shows red.

## Dry run

Once secrets/variables are set and `setup-vm.sh` + DNS + certbot are done, push a small commit
to `main` (or push to a branch and temporarily point the workflow's trigger at it) and watch the
Actions run end-to-end: build -> push to GHCR -> ssh deploy -> health check.
