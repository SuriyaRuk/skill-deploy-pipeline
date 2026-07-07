# Go-live checklist — webapp (React/Vite, GitHub -> 198.51.100.5)

## Decision summary (treat as confirmed for this run)

| Item | Value |
|---|---|
| App | React + Vite, Node 20, npm, app name `webapp` (single repo, GitHub) |
| Deploy method | Docker: build & push to GHCR, VM pulls via `docker compose` |
| Reverse proxy | Skill-generated VM-level nginx (implied by requesting `nginx` in `setup-vm.sh`) |
| VM | `198.51.100.5`, SSH user `ubuntu`, SSH port `22` |
| Domain | `app.example.com`, TLS via certbot |
| Backend API | Already running on the same VM at `127.0.0.1:8080` — **out of scope** of this pipeline (separate repo/pipeline per the skill's convention of one pipeline per repo) |
| Environment / branch | prod only, branch `main`, trigger = **auto** (push -> deploy, no manual approval) |
| Test stage | None (explicitly not requested, and no test stage was generated) |
| Image retention | Keep newest **5** tagged images, older ones pruned every deploy |
| `setup-vm.sh` components | `docker`, `nginx`, `certbot`, `ufw` only (exactly what was requested) + baseline SSH hardening. `fail2ban` and creating a *new* deploy user were **not** requested, so omitted — the existing `ubuntu` user is reused as the deploy user (added to the `docker` group) |
| Database | None added — the backend manages its own data store (if any) outside this pipeline |

### Assumed — please confirm (not specified in the request)

1. **Container host port** — assumed `127.0.0.1:8081:80` for the webapp container (behind nginx). Confirm 8081 is free on the VM (the backend already occupies 8080). Appears in `docker-compose.yml`, `deploy/deploy.sh`, and `deploy/nginx-webapp.conf`.
2. **Health check endpoint** — assumed the React default, `GET http://127.0.0.1:8081/` (root of the SPA). Confirm this is a good enough "app is up" signal, or provide a dedicated health path.
3. **Deploy path on the VM** — assumed the skill default `/opt/webapp`. Confirm or override (update `DEPLOY_PATH` variable + `setup-vm.sh` + the scp/ssh commands below).
4. **GHCR image path** — placeholder `ghcr.io/OWNER/webapp` in `docker-compose.yml` and `deploy/deploy.sh`. Replace `OWNER` with the actual GitHub org/username (lowercase — GHCR rejects uppercase paths) before the first deploy.
5. **SSH deploy keypair** — assumed none exists yet; a new one is generated below (step 2).
6. **API URL wiring** — assumed same-origin `/api` (`VITE_API_URL=/api` baked in at build time), proxied by the VM's nginx to the backend on `127.0.0.1:8080`. This avoids CORS entirely. Confirm the backend actually listens on loopback:8080 on this same VM and serves its routes under `/api`. If the backend expects a different base path, update the build-arg in `.github/workflows/deploy.yml` and the `location /api/` block in `deploy/nginx-webapp.conf`.
7. **Package manager** — assumed npm (`package-lock.json` present), per the "standard Vite React app" input.

---

## Generated files (all repo-relative)

- `.github/workflows/deploy.yml` — build (GHCR) -> deploy on every push to `main`, no test stage, auto (no manual approval)
- `Dockerfile` — Node 20 build -> `nginx:1.27-alpine` serve
- `nginx.conf` — baked into the app image (SPA static + cache headers only, no `/api` — that's handled by the outer VM nginx)
- `docker-compose.yml` — runs on the VM, binds the container to `127.0.0.1:8081`
- `deploy/deploy.sh` — pull, up, health check, rollback to last good SHA, prune to 5 images
- `deploy/nginx-webapp.conf` — VM-level nginx site for `app.example.com`: proxies `/` to the container (8081) and `/api/` to the existing backend (`127.0.0.1:8080`)
- `setup-vm.sh` — installs docker, nginx, certbot, ufw + baseline SSH hardening
- `.env.example` — copy to the real `.env` on the VM (no runtime vars needed today)

## 0. Fill in the OWNER placeholder

`docker-compose.yml` and `deploy/deploy.sh` both use `ghcr.io/OWNER/webapp`. Replace `OWNER` with your actual GitHub org/username, **lowercase**, in both files before the first deploy.

## 1. CI secrets & variables (GitHub -> Settings -> Secrets and variables -> Actions)

**Secrets** (masked):
- `SSH_PRIVATE_KEY` — private half of the deploy keypair (see step 2)
- `SSH_KNOWN_HOSTS` — output of `ssh-keyscan -p 22 198.51.100.5`

**Variables** (repo or `production` environment):
- `VM_HOST` = `198.51.100.5`
- `SSH_USER` = `ubuntu`
- `SSH_PORT` = `22`
- `DEPLOY_PATH` = `/opt/webapp` (assumed — confirm, see item 3 above)

`GITHUB_TOKEN` needs no setup; it's automatic and already scoped for the GHCR push in the workflow (`packages: write`).

## 2. Deploy SSH keypair

```
ssh-keygen -t ed25519 -f deploy_key -C "ci-deploy" -N ""
```
- Private key (`deploy_key`) -> GitHub secret `SSH_PRIVATE_KEY`
- Public key (`deploy_key.pub`) -> append to `ubuntu`'s `~/.ssh/authorized_keys` on the VM (there's a commented line for this in `setup-vm.sh`)
- Pin the host key: `ssh-keyscan -p 22 198.51.100.5` -> paste the output into `SSH_KNOWN_HOSTS`. Never set `StrictHostKeyChecking=no` — it defeats the point of pinning.

## 3. Registry pull credential on the VM

One-time only (credentials persist in `~/.docker/config.json`, the pipeline never re-sends them):
```
docker login ghcr.io -u <your-github-username> -p <PAT with read:packages scope>
```
If the GHCR package is created private on first push, either make it public or make sure this PAT's account has read access to it.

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
4. Once DNS resolves: `certbot --nginx -d app.example.com` (installed by `setup-vm.sh`). Verify auto-renew: `certbot renew --dry-run`.

## 6. Branch protection

Protect `main` in GitHub (required for the `production` environment reference in the workflow to mean anything). This deploy is **auto** (push to `main` -> live, no approval gate) per the request — if a manual gate is wanted later, add required reviewers under Settings -> Environments -> production.

## Notes

- **Same-origin API, no CORS**: the frontend is built with `VITE_API_URL=/api` and the VM's nginx proxies `/api/` to the existing backend on `127.0.0.1:8080`. Since everything is same-origin through nginx, no CORS configuration is needed on the backend.
- **Backend on :8080 is untouched by this pipeline** — it's assumed to already be running on the VM; this setup only adds the frontend container plus the nginx site in front of both.
- **Image retention**: `deploy/deploy.sh` keeps the newest 5 tagged images and prunes older ones after every successful deploy (never a blanket `docker image prune -a`, since other services may run on this VM).
- **Rollback**: if the post-deploy health check against `http://127.0.0.1:8081/` fails, `deploy.sh` automatically redeploys the last known-good SHA and exits non-zero so the GitHub Actions run shows red.
- **fail2ban / dedicated deploy user**: neither was requested, so `setup-vm.sh` doesn't install/create them. The existing `ubuntu` user is used for deploys; SSH key-only auth + `PermitRootLogin no` are applied as a baseline regardless.

## Dry run

Once secrets/variables are set and `setup-vm.sh` + DNS + certbot are done, push a small commit to `main` (or push to a branch and temporarily point the workflow's trigger at it) and watch the Actions run end-to-end: build -> push to GHCR -> ssh deploy -> health check.
