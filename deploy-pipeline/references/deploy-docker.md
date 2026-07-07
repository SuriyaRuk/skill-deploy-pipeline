# Deploy method: Docker (registry → VM pull)

Pipeline: `build` builds and pushes the image to the platform registry (GitHub → GHCR `ghcr.io/<owner>/<repo>`, GitLab → `$CI_REGISTRY_IMAGE`), tagged `:<commit-sha>` and `:latest`. `deploy` ssh-es to the VM and runs `deploy.sh`.

## On the VM

- Deploy path (from interview, default `/opt/<app>`): holds `docker-compose.yml`, `.env`, `deploy.sh`, `.last_good_sha`.
- **Create the path if missing, never clobber if present**: the deploy step runs `mkdir -p <deploy-path>` before copying (so first deploy works on a fresh VM), and only ever copies the pipeline-owned files (`docker-compose.yml`, `deploy.sh`) — never `rm -rf` or overwrite anything else living there (`.env`, `dbdata/`, user files must survive every deploy).
- Registry login for pulls:
  - **GitHub/GHCR**: the deploy job pipes its own `GITHUB_TOKEN` into `docker login ghcr.io --password-stdin` over ssh on every deploy (job needs `packages: read`). No PAT ever lives on the VM; the token expires with the job. See `github-actions.md` for the exact step.
  - **GitLab**: one-time `docker login` with a deploy token scoped `read_registry`; it persists in `~/.docker/config.json`.
  - Self-hosted runner (either platform): the job runs on the VM, so login locally with the job's built-in token (`GITHUB_TOKEN` / `$CI_JOB_TOKEN`) — nothing stored.
- compose references `image: <registry>/<repo>:${IMAGE_TAG}` and `env_file: .env`.

## deploy.sh contract (template: `assets/deploy.sh.template`)

1. `IMAGE_TAG` comes in from CI (the commit SHA).
2. `docker compose pull && docker compose up -d`.
3. Health check with retries (Spring `/actuator/health`, React `/`) against the host port from the interview.
4. **Failure → rollback**: re-run `up -d` with `IMAGE_TAG=$(cat .last_good_sha)`, then exit non-zero so CI marks the deploy failed.
5. **Success**: write the new SHA to `.last_good_sha`; prune old images keeping {{KEEP_IMAGES}} versions (filter by the image repo, sort by created, remove the tail — never `prune -a` blindly, other services may run on the VM).

## Ports & nginx

Ports come from the interview as `host:container`. When nginx on the VM fronts the app, bind loopback: `127.0.0.1:8080:8080` — the container is then unreachable from the internet except through nginx. Only bind `0.0.0.0` if the user explicitly wants direct access.

## DB in compose (if the user chose "create new DB")

- Add the service (e.g. `postgres:16`) with credentials from `.env`, a `healthcheck`, and `depends_on: { db: { condition: service_healthy } }` on the app.
- Data volume: bind mount **`./dbdata:/var/lib/postgresql/data`** (relative to the deploy path) — visible on disk next to the compose file, trivially easy to locate and back up.
- **Never expose the DB port to the host** unless the user asks; the app reaches it on the compose network by service name.
- Warn: DB data lives only on this single VM — back it up (`pg_dump` cron at minimum).

## Multiple environments on one VM

Separate deploy paths + separate compose project names (`-p <app>-staging`) + different host ports; nginx routes by server_name.
