# CI/CD Setup Checklist — orderapi (Spring Boot -> GitLab CI -> Docker on VM)

Generated files (copy these into the repo root / paths shown, preserving structure):

| File | Repo path |
|---|---|
| `Dockerfile` | `/Dockerfile` |
| `.dockerignore` | `/.dockerignore` |
| `docker-compose.yml` | `/docker-compose.yml` |
| `.gitlab-ci.yml` | `/.gitlab-ci.yml` |
| `application-prod.yml` | `/src/main/resources/application-prod.yml` |

## Assumptions made (nothing else was provided)

- Standard Spring Boot + Maven project, Java 17, artifact name `orderapi`, jar built at `target/*.jar`.
- `pom.xml` already has `spring-boot-starter-data-jpa`, `postgresql` driver, and `flyway-core` (since dev already talks to a Postgres DB and Flyway migrations already exist under `src/main/resources/db/migration`). Nothing needed to change there.
- `application-dev.yml` contains a typical hardcoded dev datasource (`jdbc:postgresql://localhost:5432/orderapi_dev`, hardcoded user/password, `ddl-auto: update`, `show-sql: true`). `application-prod.yml` was written by copying that shape and:
  - replacing hardcoded host/DB name/user/password with env vars (`DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USERNAME`, `DB_PASSWORD`) supplied by `docker-compose.yml` at container start,
  - switching `ddl-auto` to `validate` (Flyway owns the schema in prod),
  - disabling `show-sql`/SQL formatting and trimming log verbosity.
  - If your real `application-dev.yml` differs, adjust `application-prod.yml` to match your actual property names before deploying.
- GitLab project has **Container Registry** enabled (used to store the 3 kept image versions).
- The VM already has Docker Engine + the `docker compose` plugin installed, and the `deploy` user is already in the `docker` group — this is standard VM prep and was intentionally **not** scripted, per your request to skip `setup-vm.sh`. One-time manual steps are below.

## One-time VM preparation (manual — no setup-vm.sh, do this once via SSH)

```bash
ssh -p 2222 deploy@203.0.113.10

sudo mkdir -p /opt/orderapi
sudo chown deploy:deploy /opt/orderapi
cd /opt/orderapi

# Create the DB credentials file used by docker-compose.yml.
# This file NEVER goes through the pipeline or git — it stays only on the VM.
cat > .env <<'EOF'
DB_NAME=orderapi
DB_USERNAME=orderapi
DB_PASSWORD=<choose-a-strong-password>
EOF
chmod 600 .env
```

Confirm Docker + compose plugin are present: `docker --version && docker compose version`.

## GitLab project setup

1. **CI/CD Variables** (Settings > CI/CD > Variables):
   | Key | Value | Notes |
   |---|---|---|
   | `SSH_PRIVATE_KEY` | private key for a keypair whose **public** key is added to `deploy`'s `~/.ssh/authorized_keys` on the VM | Type "File" or masked variable, Protected |
   | `REGISTRY_DEPLOY_USER` | username of a GitLab **Deploy Token** (Settings > Repository > Deploy tokens) scoped to `read_registry` | used so the VM's registry login doesn't rely on the job-scoped `CI_JOB_TOKEN`, which expires when the job ends |
   | `REGISTRY_DEPLOY_TOKEN` | the Deploy Token's password | Masked |

2. **Protected branch**: mark `main` as protected, and mark the above variables "Protected" so they're only exposed on pipelines running against `main`.

3. **Environment / manual approval**: the `deploy-production` job in `.gitlab-ci.yml` is `when: manual` and only runs `if: $CI_COMMIT_BRANCH == "main"`, targeting a GitLab `environment: production`. This gives you the "manual approve" gate you asked for — after `unit-test` and `docker-build-push` succeed on `main`, the pipeline pauses and someone must click **Play** on `deploy-production` in the GitLab UI (Deployments > Environments, or the pipeline graph).
   - Optionally add required approvers under Settings > CI/CD > Protected Environments for `production` to restrict who can click Play.

4. **Image retention (keep 3 versions)** is handled two ways:
   - The `deploy-production` job prunes local images on the VM after each deploy, keeping only the 3 most recent `orderapi` tags (script step 4 in `.gitlab-ci.yml`).
   - Recommended: also set a **Container Registry cleanup policy** in GitLab (Settings > Packages and registries > Clean up image tags) keeping the most recent 3 tags matching `orderapi`, so the registry itself doesn't grow unbounded either.

## Pipeline summary (`.gitlab-ci.yml`)

```
test (unit-test) -> docker (docker-build-push) -> deploy (deploy-production, manual, main only)
```

- **unit-test**: `mvn test` on `maven:3.9.9-eclipse-temurin-17`, publishes JUnit report.
- **docker-build-push**: builds the multi-stage `Dockerfile` (Maven build + JRE runtime, non-root user, healthcheck), tags with both `$CI_COMMIT_SHORT_SHA` and `latest`, pushes to `$CI_REGISTRY_IMAGE`.
- **deploy-production**: manual, `main`-only. SSHes to `deploy@203.0.113.10:2222`, scp's `docker-compose.yml` to `/opt/orderapi/`, logs the VM into the registry with the Deploy Token, runs `docker compose pull && docker compose up -d`, then prunes old images.

## Runtime topology on the VM (`docker-compose.yml`)

- `db`: `postgres:16-alpine`, created fresh on the VM (not an existing managed DB), data persisted in the `orderapi-db-data` named volume, **not** exposed to the host — reachable only from `app` over the internal `orderapi-net` network.
- `app`: the pushed image, `SPRING_PROFILES_ACTIVE=prod`, connects to `db` using `DB_HOST=db`; **published as `127.0.0.1:8080:8080`** exactly as requested (not reachable from outside the VM — put a reverse proxy in front if external access is needed later).
- Flyway migrations already in the project (`src/main/resources/db/migration`) run automatically on app startup against the fresh Postgres instance — no separate migration step needed.

## Verifying a deploy

```bash
ssh -p 2222 deploy@203.0.113.10 "cd /opt/orderapi && docker compose ps"
ssh -p 2222 deploy@203.0.113.10 "curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/actuator/health"
```

## Things you may want to revisit later

- No reverse proxy / TLS is set up (out of scope here, app is bound to `127.0.0.1` only). Add nginx/Caddy on the VM if you need public HTTPS access.
- No automated DB backup for the Postgres volume was set up — consider a cron `pg_dump` or volume snapshot if this data matters long-term.
- `application-prod.yml` was written from an assumed dev config shape; double check it against the real `application-dev.yml` property names/paths before the first prod deploy.
