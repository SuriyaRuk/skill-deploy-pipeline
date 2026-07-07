# GitHub -> GitLab CI Mirror + No-SSH Self-Hosted Deploy — Setup Checklist

## What this delivers

A Spring Boot (Java 17, Maven, app "api") project that keeps GitHub as the
place developers push to, but runs its actual pipeline in **GitLab CI**,
using a **self-hosted GitLab Runner installed directly on the target
Ubuntu VM**. Because the runner lives on the same machine it deploys to,
CI never needs an inbound SSH connection to the VM at all — the runner
only makes outbound HTTPS calls to GitLab to poll for jobs.

```
Developers --push--> GitHub repo
                         │
                         │ GitLab "pull mirror" (polls GitHub)
                         ▼
                  GitLab project  ──trigger──> .gitlab-ci.yml pipeline
                                                     │
                                        (test / build / dockerize /
                                         deploy / cleanup)
                                                     │
                                                     ▼
                          Self-hosted GitLab Runner (shell executor)
                          running ON api.mycorp.co.th (Ubuntu VM)
                                                     │
                                     docker compose up -d (local, no SSH)
                                                     │
                                                     ▼
                      Container "api"  <-- 127.0.0.1:9090:8080
                                                     │
                                        Nginx (443, TLS) reverse proxy
                                                     │
                                       https://api.mycorp.co.th (public)
```

Only branch **`release`** triggers build → docker image → deploy →
cleanup. All other branches/MRs only run the `test` stage.

## Assumptions made (nothing was provided beyond "standard Spring Boot
Maven project, Java 17, app name api, no Dockerfile")

- Build tool: Maven (`mvn`), producing exactly one jar under `target/*.jar`.
- Spring Boot Actuator is present (or will be added) so `/actuator/health`
  exists — used for the Docker `HEALTHCHECK` and the deploy script's
  health check / auto-rollback. If not present yet, add
  `spring-boot-starter-actuator` to `pom.xml`.
- Single-VM setup: the same self-hosted runner both **builds** the app
  and **runs** it. No container registry is used — the Docker image is
  built locally on the VM and consumed by the same host, so nothing needs
  to be pushed/pulled over the network. (If you later add a second
  runner/VM, switch to pushing images to the GitLab Container Registry —
  noted below as an optional enhancement.)
- Runner executor: **shell** (not Docker-in-Docker) — CI jobs run as
  plain shell commands directly on the Ubuntu host, using Maven/JDK17 and
  Docker installed on that host. This is the simplest way to avoid any
  SSH/remote-exec step.
- "3 versions" = keep the last 3 deployed releases (image + release
  directory) on disk for instant rollback; older ones are pruned
  automatically after each successful deploy.
- Port mapping `127.0.0.1:9090:8080` means the container is bound to
  loopback only; Nginx on the same VM terminates TLS on 443 and reverse
  proxies to `127.0.0.1:9090`. The app itself is never directly reachable
  from the internet.
- Firewall: only 80/443 need to be open inbound on the VM for the app.
  No CI-related inbound port is ever required.

## Files delivered (repo-relative — drop these into the existing GitHub/
GitLab repo root)

| Path | Purpose |
|---|---|
| `Dockerfile` | Runtime-only image (`eclipse-temurin:17-jre-jammy`), non-root user, healthcheck |
| `.dockerignore` | Keeps the build context small |
| `.gitlab-ci.yml` | Pipeline: test (all branches) → build → dockerize → deploy → cleanup (release branch only, automatic) |
| `deploy/docker-compose.yml` | Compose template deployed to `/opt/api/releases/<version>/` on each deploy |
| `deploy/.env.runtime.example` | Template for VM-only secrets file (`/opt/api/.env.runtime`), never committed |
| `deploy/nginx/api.mycorp.co.th.conf` | Nginx TLS reverse proxy config, 443 → `127.0.0.1:9090` |
| `deploy/scripts/deploy.sh` | Release/switch/health-check/auto-rollback logic |
| `deploy/scripts/rollback.sh` | Manual rollback to previous or specific version |
| `deploy/scripts/cleanup.sh` | Prunes releases/images beyond the last 3 |
| `deploy/runner/install-gitlab-runner.sh` | One-time VM prep: JDK17, Maven, Docker, GitLab Runner |
| `deploy/runner/register-runner.sh` | Registers the VM as a project runner (shell executor, tag `prod-vm-shell`) |
| `deploy/mirror/setup-pull-mirror.sh` | Optional API helper to configure GitHub→GitLab pull mirroring |

## Manual, one-time setup steps (cannot be done by files alone)

1. **Create the GitLab project** and set the GitHub repo as a pull
   mirror:
   - GitLab UI: Project → Settings → Repository → Mirroring repositories
     → Git repository URL = your GitHub HTTPS URL (+ PAT if private) →
     Direction: **Pull** → check **"Trigger pipelines for mirror
     updates"** → Mirror.
   - Or run `deploy/mirror/setup-pull-mirror.sh <gitlab-host>
     <project-id> <owner/repo> [github-token]` (needs `GITLAB_TOKEN` env
     var with API scope) to do the same via API.
   - Protect the `release` branch in GitLab (Settings → Repository →
     Protected branches) so only the mirrored/authorized pushes can move
     it.

2. **Prepare the Ubuntu VM** (`api.mycorp.co.th`):
   - Copy the `deploy/` folder to the VM (or just clone the repo there
     once, since the runner will re-clone it per job anyway).
   - `sudo bash deploy/runner/install-gitlab-runner.sh` — installs
     JDK17, Maven, Docker Engine + compose plugin, and GitLab Runner;
     creates `/opt/api/releases` and `/opt/api/logs`.
   - Get a runner token from GitLab: Project → Settings → CI/CD →
     Runners → "Create project runner" (or the legacy registration
     token, both work).
   - `sudo bash deploy/runner/register-runner.sh https://<gitlab-host>
     <token>` — registers the VM with executor `shell` and tag
     `prod-vm-shell` (matches the `default: tags:` in `.gitlab-ci.yml`).
   - `sudo cp deploy/.env.runtime.example /opt/api/.env.runtime`, then
     edit it with real DB/secret values (`chmod 600`, owned by
     `gitlab-runner`). This file is never committed to git.

3. **DNS + TLS + reverse proxy**:
   - Point `api.mycorp.co.th` A record at the VM's public IP.
   - Install Nginx, copy `deploy/nginx/api.mycorp.co.th.conf` to
     `/etc/nginx/sites-available/`, symlink into `sites-enabled/`.
   - Issue a cert: `certbot certonly --webroot -w /var/www/certbot -d
     api.mycorp.co.th`, then `nginx -t && systemctl reload nginx`.
   - Firewall: allow inbound 80/443 only; do **not** open SSH/22 to the
     internet for CI purposes (any admin SSH access you keep should be
     managed separately, e.g. bastion + key auth + allow-listed IPs).

4. **First deploy**: push (or merge) to `release` on GitHub. The pull
   mirror syncs to GitLab, the pipeline runs `test → build → dockerize →
   deploy → cleanup` automatically on the VM's own runner, and the app
   comes up behind Nginx at `https://api.mycorp.co.th`.

## Rollback

- Automatic: `deploy/scripts/deploy.sh` health-checks
  `http://127.0.0.1:9090/actuator/health` after every deploy; on failure
  it flips `/opt/api/current` back to the previous release and restarts,
  then fails the pipeline job so it's visible in GitLab.
- Manual: on the VM, run `bash /opt/api/current/../../deploy/scripts/rollback.sh`
  (or from a repo checkout: `deploy/scripts/rollback.sh [version]`) to
  roll back to the previous or a specific kept version.
- Retention: exactly 3 releases/images are kept at all times
  (`deploy/scripts/cleanup.sh`, driven by `/opt/api/deployed_versions.txt`).

## Security rationale (why no inbound SSH is needed)

- The GitLab Runner process on the VM only opens **outbound** HTTPS
  connections to GitLab to long-poll for jobs — this is standard
  GitLab Runner behavior, no inbound port required.
- Because the runner IS the deploy target, `deploy.sh` runs `docker
  compose up -d` as a local shell command in the same job — there is no
  network hop (no `ssh user@host ...`, no `scp`) at any point in the
  pipeline.
- The only inbound ports the VM needs open are 80/443 for the reverse
  proxy; the app container itself is bound to `127.0.0.1:9090` and is
  unreachable from outside even if the firewall were misconfigured.
- Runner registration token / auth token and any GitLab/GitHub PATs used
  in `deploy/mirror/setup-pull-mirror.sh` should be stored as masked/
  protected GitLab CI/CD variables or handled out-of-band — never
  committed to the repo.

## Optional enhancements (not implemented, called out for awareness)

- Add a second, separate build-only runner and push images to the
  GitLab Container Registry if you later split "build" and "prod" onto
  different machines.
- Add Trivy/Grype image scanning as an extra CI stage before `deploy`.
- Add Slack/Teams notification jobs on pipeline success/failure.
- Swap the manual `/opt/api/.env.runtime` file for GitLab CI/CD
  protected variables injected at deploy time, if you prefer not to
  manage a secrets file on the host at all.
