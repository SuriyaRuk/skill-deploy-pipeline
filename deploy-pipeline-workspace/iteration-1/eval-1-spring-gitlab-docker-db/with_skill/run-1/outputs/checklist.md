# Deploy Pipeline Checklist — orderapi (Spring Boot -> GitLab CI -> Docker -> VM)

Generated files:
- `.gitlab-ci.yml` — stages `test` -> `build` -> `deploy`, deploy is `main`-only and **manual** (`when: manual`).
- `Dockerfile` — multi-stage Maven build (Java 17) -> `eclipse-temurin:17-jre` runtime, non-root user.
- `docker-compose.yml` — app service (loopback `127.0.0.1:8080:8080`) + new Postgres 16 `db` service with volume + healthcheck.
- `deploy/deploy.sh` — pull, up, health-check with rollback to `.last_good_sha`, prunes images beyond 3 kept versions.
- `.env.example` — template for the real `.env` you create on the VM.
- `src/main/resources/application-prod.yml` — copied from `application-dev.yml`, hardcoded DB values replaced with `${DB_URL}/${DB_USER}/${DB_PASSWORD}`.

No `setup-vm.sh` was generated (explicitly not requested) — the VM is assumed already prepared with Docker + the Compose plugin installed and reachable at `deploy@203.0.113.10:2222`.

## Manual steps left

1. **Fix the registry image path.** `docker-compose.yml` and `deploy/deploy.sh` both contain the placeholder `registry.gitlab.com/<GROUP>/<PROJECT>` — replace it with your project's actual `$CI_REGISTRY_IMAGE` (visible in the GitLab project under Packages & Registries -> Container Registry, or by echoing it in a pipeline job).

2. **Create GitLab CI/CD variables** (Settings -> CI/CD -> Variables), masked + protected where noted:
   - `SSH_PRIVATE_KEY` — private half of a dedicated deploy keypair (masked, protected).
   - `SSH_KNOWN_HOSTS` — output of `ssh-keyscan -p 2222 203.0.113.10` (masked, protected). Never rely on `StrictHostKeyChecking=no`.
   - Optionally move `VM_HOST` (`203.0.113.10`), `SSH_USER` (`deploy`), `SSH_PORT` (`2222`), `DEPLOY_PATH` (`/opt/orderapi`) out of the committed `.gitlab-ci.yml` and into variables if you don't want them in git history.

3. **Generate the deploy SSH keypair** if you don't already have one:
   ```
   ssh-keygen -t ed25519 -f deploy_key -C "ci-deploy" -N ""
   ```
   - Public key (`deploy_key.pub`) -> append to `~deploy/.ssh/authorized_keys` on the VM.
   - Private key (`deploy_key`) -> paste as the `SSH_PRIVATE_KEY` CI variable. Never paste the private key into chat/tickets.

4. **Registry pull credential on the VM** (one-time): create a GitLab Deploy Token (Settings -> Repository -> Deploy tokens, scope `read_registry`), then on the VM as the `deploy` user:
   ```
   docker login registry.gitlab.com -u <deploy-token-username> -p <deploy-token>
   ```
   Credentials persist in `~/.docker/config.json` — the pipeline does not re-send them on every deploy.

5. **Prepare the deploy path on the VM**:
   ```
   sudo mkdir -p /opt/orderapi && sudo chown deploy:deploy /opt/orderapi
   ```
   Copy `.env.example` to `/opt/orderapi/.env`, fill in `DB_PASSWORD` (and confirm `DB_NAME`/`DB_USER`/`DB_URL`), then:
   ```
   chmod 600 /opt/orderapi/.env
   ```
   Never commit the real `.env`.

6. **Verify Postgres data durability.** The new DB lives entirely in the `dbdata` Docker volume on this single VM — set up a `pg_dump` cron job (or equivalent) for backups; there is no managed DB redundancy here.

7. **Confirm the Flyway migrations already in the project run against the new DB.** They execute automatically on Spring Boot startup — no separate migration step needed. The health check in `deploy.sh` waits up to ~200s (40 x 5s) to give Postgres + Flyway time on first boot; increase further if migrations are heavy.

8. **Confirm `spring-boot-starter-actuator` is a dependency** in `pom.xml` so `/actuator/health` exists (used by `deploy.sh`'s health check and by `application-prod.yml`'s `management.endpoints.web.exposure.include: health`). Add it if missing.

9. **Protect the `main` branch** (Settings -> Repository -> Protected branches) so the protected CI variables are actually available to the pipeline, and so only authorized users can push/merge to it.

10. **Manual-approval gate**: the `deploy` job already uses `when: manual`, which blocks the pipeline until someone clicks "play" in the GitLab UI. If you want to restrict *who* can click it, protect the `production` environment (Settings -> CI/CD -> Environments) and add required approvers/deployment rules.

11. **Firewall on the VM**: only open the SSH port — `ufw allow 2222/tcp`. Do **not** open `8080`; the app is bound to `127.0.0.1:8080` on purpose and is not reachable from the internet. If you later want public HTTP access, add nginx (not requested/generated here) and open `80`/`443` instead.

12. **Dry run**: push this pipeline on a branch (or merge to `main`), let `test` and `build` run automatically, then manually trigger `deploy` and watch the first run — confirm the app container starts, Postgres becomes healthy, Flyway migrates, and `/actuator/health` returns 200 on `127.0.0.1:8080`.
