# Deploy pipeline checklist — api (Spring Boot → api.mycorp.co.th)

Setup summary: GitHub stays primary (devs push/PR there); a mirror workflow
pushes every commit to GitLab, where `.gitlab-ci.yml` actually runs
test → build → deploy on the `release` branch, auto (no manual approval).
Deploy runs on a **self-hosted GitLab Runner installed on the VM itself**, so
no inbound SSH is ever needed — port 22 stays closed to the internet.

Generated files (paths relative to the repo root):

```
.github/workflows/mirror.yml     GitHub -> GitLab mirror (only workflow on GitHub)
.gitlab-ci.yml                   test -> build -> deploy, runs on GitLab
Dockerfile                       multi-stage build, Java 17, exposes 8080
docker-compose.yml               app service, 127.0.0.1:9090:8080, env_file .env
deploy/deploy.sh                 pull -> up -d -> health check -> rollback -> prune (keep 3)
.env.example                     runtime vars for .env on the VM (not committed)
nginx/api.mycorp.co.th.conf      reverse proxy 80 -> 127.0.0.1:9090
setup-vm.sh                      docker, nginx, certbot, ufw (no SSH port opened)
mirror-setup.md                  GitHub<->GitLab mirror steps
runner-setup.md                  GitLab Runner install/register on the VM
```

## Manual steps left

1. **GitLab project**: create the empty `api` project, note its namespace,
   replace every `<gitlab-group>` placeholder in `.github/workflows/mirror.yml`,
   `docker-compose.yml`, and `deploy/deploy.sh` with the real path.

2. **Mirror token**: create a GitLab access token (`write_repository` scope),
   add it to GitHub as secret `GITLAB_TOKEN`. Full steps: `mirror-setup.md`.
   Calendar its expiry.

3. **Install the self-hosted GitLab Runner on the VM**, executor `shell`, tag
   `vm-prod`, add its user to the `docker` group, mark it Protected so it only
   runs jobs from the protected `release` branch. Full steps: `runner-setup.md`.
   This is what removes the need for any inbound SSH.

4. **Registry pull credential on the VM**: GitLab → Settings → Repository →
   Deploy tokens, scope `read_registry`. Run `docker login registry.gitlab.com`
   once as the `gitlab-runner` user (persists in its `~/.docker/config.json`).

5. **Protect the `release` branch** in GitLab (Settings → Repository →
   Protected branches) — this is what makes the protected runner and any
   protected CI/CD variables actually available to the pipeline.

6. **Create `.env` on the VM** at `/opt/api/.env` from `.env.example`,
   `chmod 600`, owned by `gitlab-runner` (or whichever user runs
   `docker compose`).

7. **Run `setup-vm.sh` as root** on the Ubuntu VM (installs docker, nginx,
   certbot, ufw — deliberately does NOT open port 22 to the internet). Copy
   `nginx/api.mycorp.co.th.conf` into `/etc/nginx/sites-available/`, enable it,
   `nginx -t && systemctl reload nginx`.

8. **DNS**: point `api.mycorp.co.th` at the VM's public IP.

9. **TLS**: once DNS resolves, run `certbot --nginx -d api.mycorp.co.th` on the
   VM; auto-renew is installed by certbot as a systemd timer — verify with
   `certbot renew --dry-run`.

10. **Health check accuracy**: the project has no confirmed
    `spring-boot-starter-actuator` dependency yet, so `deploy/deploy.sh` health-checks
    the root path `/`. Recommended: add the actuator dependency, expose only
    `health` (`management.endpoints.web.exposure.include: health`), then change
    `HEALTH_URL` in `deploy/deploy.sh` to `http://127.0.0.1:9090/actuator/health`
    for a real readiness check instead of "the port answers at all."

11. **`application-prod.yml`**: confirm it exists (or create it by copying
    `application.yml`). Externalize DB URL/credentials and any other
    environment-specific values as `${VAR}` placeholders resolved from `.env`
    — nothing environment-specific should be hardcoded or baked into the image.

12. **No database was requested** for this deploy. If one gets added later,
    see `deploy-docker.md`'s pattern (compose service + named volume +
    healthcheck, no published port, `depends_on: service_healthy`).

13. **SSH stays closed** by design. If an admin ever needs a shell on the VM,
    use the cloud provider's console/serial access or a private VPN/bastion —
    do not open port 22 in `ufw` to the public internet just for convenience.

## Dry run

Once steps 1–9 are done: push a commit to `release` (or merge into it) on
**GitHub**. Watch it mirror to GitLab (Repository → Commits), then watch the
GitLab pipeline (CI/CD → Pipelines) run `test` → `build` → `deploy`. Confirm
`https://api.mycorp.co.th` responds after the `deploy` job finishes.
