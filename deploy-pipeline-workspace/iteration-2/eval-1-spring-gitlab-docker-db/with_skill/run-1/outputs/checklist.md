# Deploy pipeline — orderapi (Spring Boot / GitLab / Docker)

## Decision summary

**Confirmed directly from your request:**

- App: Spring Boot, Maven (plain, no wrapper), Java 17, app name `orderapi`
- Git platform: GitLab, deploy branch `main` → `production` environment
- Deploy method: Docker — build & push to GitLab Container Registry, VM pulls
- VM: `203.0.113.10`, SSH user `deploy`, SSH port `2222`
- Deploy path on VM: `/opt/orderapi`
- Exposed: `127.0.0.1:8080` (loopback bind)
- Trigger: **manual approval** on `main`
- Tests: unit tests exist under `src/test` → `test` stage runs `mvn -B test` (plain Maven, no wrapper)
- Database: brand-new Postgres created as a compose service on the VM (not external); Flyway migrations already exist in the project and run automatically on app startup
- Image retention: keep **3** versions on the VM, older ones pruned by `deploy.sh`
- `setup-vm.sh`: **not generated** — you said the VM doesn't need one
- `Dockerfile`: didn't exist in the project → generated (multi-stage Maven build → JRE runtime)
- `application-prod.yml`: didn't exist → created by copying the structure of `application-dev.yml`, with hardcoded dev DB values replaced by env-var placeholders (`${DB_URL}`, `${DB_USER}`, `${DB_PASSWORD}`)

**Assumed — please confirm before relying on this in production:**

1. **Spring profile name** = `prod` (inferred from "copy application-dev.yml to prod"). Config file is `application-prod.yml`, activated via `SPRING_PROFILES_ACTIVE=prod` in `.env`.
2. **Health check endpoint** — whether `spring-boot-starter-actuator` is a dependency was not stated. Assumed **not present**, so `deploy/deploy.sh` health-checks the app root (`http://127.0.0.1:8080/`) instead of `/actuator/health`. If actuator is (or will be) on the classpath, add it, uncomment `management.endpoints.web.exposure.include: health` in `application-prod.yml`, and change `HEALTH_URL` in `deploy.sh` to `.../actuator/health`.
3. **Reverse proxy / nginx** — not specified whether this pipeline should manage a VM nginx config. Only a loopback bind (`127.0.0.1:8080`) and no domain name were given, so **no nginx config was generated** and no certbot/TLS setup was produced. The app is reachable on the VM only via SSH tunnel or a proxy you manage separately. Tell us if you want an `nginx-spa-proxy`-style vhost added later (you'll need to supply a domain).
4. **Container port** assumed `8080` (matching the host port) — only one port number was given, mapped as `8080:8080`.
5. **SSH deploy keypair** — not stated whether one already exists. Assumed it needs to be created:
   ```
   ssh-keygen -t ed25519 -f deploy_key -C "ci-deploy" -N ""
   ```
   Public half → `deploy` user's `~/.ssh/authorized_keys` on the VM. Private half → GitLab CI/CD variable `SSH_PRIVATE_KEY`. If you already have a keypair, just map the two halves the same way.
6. **Environments** — assumed **prod only** (no staging mentioned).
7. **DB name / user** — not given, assumed `orderapi` for both `DB_NAME` and `DB_USER`. Set the real `DB_PASSWORD` yourself in `.env` on the VM.
8. **GitLab registry path** — the exact `group/project` path wasn't provided. `.env.example` uses a placeholder `CI_REGISTRY_IMAGE=registry.gitlab.com/<group>/<project>` that must be replaced with the real path (visible under **Packages & Registries → Container Registry** in your GitLab project). This is needed because `deploy.sh`/`docker-compose.yml` run on the VM, outside the CI job, so they can't read GitLab's built-in `$CI_REGISTRY_IMAGE` automatically.
9. **VM baseline** — since no `setup-vm.sh` was requested, assumed Docker + the Docker Compose plugin are already installed, the `deploy` user already exists with key-only SSH auth, and a firewall (ufw) already restricts inbound traffic to port `2222/tcp` (plus 80/443 only if you add a proxy later). Say the word if the VM actually needs bootstrapping and we'll generate `setup-vm.sh`.

---

## Files generated

| File | Purpose |
|---|---|
| `.gitlab-ci.yml` | `test` → `build` → `deploy` pipeline, manual gate on `main` |
| `Dockerfile` | Multi-stage Maven 17 build → `eclipse-temurin:17-jre` runtime |
| `docker-compose.yml` | App service + new Postgres 16 `db` service (bind-mounted `./dbdata`) |
| `deploy/deploy.sh` | Pull → up → health check → rollback → prune to 3 images |
| `.env.example` | Template for the real `.env` you create on the VM |
| `src/main/resources/application-prod.yml` | Prod profile, env-var-driven datasource config |

No `setup-vm.sh` and no nginx config were generated (see assumptions 3 and 9 above).

## Manual steps left

1. **GitLab CI/CD Variables** (Settings → CI/CD → Variables):
   - `SSH_PRIVATE_KEY` — masked + protected — private half of the deploy keypair
   - `SSH_KNOWN_HOSTS` — masked + protected — output of `ssh-keyscan -p 2222 203.0.113.10`
   - `VM_HOST` = `203.0.113.10`
   - `SSH_USER` = `deploy`
   - `SSH_PORT` = `2222`
   - `DEPLOY_PATH` = `/opt/orderapi`
   - (`CI_REGISTRY_IMAGE` / `CI_REGISTRY_USER` / `CI_REGISTRY_PASSWORD` are GitLab predefined variables — nothing to add for the `build` job.)

2. **Deploy SSH keypair**: generate it if you don't already have one (see assumption 5), put the public key in `authorized_keys` on the VM, the private key in `SSH_PRIVATE_KEY`. Pin the VM host key with `ssh-keyscan -p 2222 203.0.113.10` into `SSH_KNOWN_HOSTS` — never use `StrictHostKeyChecking=no`.

3. **Registry pull credential on the VM**: create a GitLab Deploy Token (Settings → Repository → Deploy tokens) scoped `read_registry`, then once on the VM:
   ```
   docker login registry.gitlab.com -u <deploy-token-username> -p <deploy-token>
   ```
   Credentials persist in `~/.docker/config.json` — no need to resend on every deploy.

4. **Create `.env` on the VM** at `/opt/orderapi/.env` from `.env.example`: fill in the real `CI_REGISTRY_IMAGE` path, `DB_PASSWORD`, and confirm `DB_URL`/`DB_USER`/`DB_NAME`. `chmod 600 .env`, owned by the `deploy` user.

5. **Postgres data directory**: `/opt/orderapi/dbdata` will be created by compose on first `up`; back it up regularly (`pg_dump` cron at minimum) — the data lives only on this one VM.

6. **Protect the `main` branch** (Settings → Repository → Protected branches) so the masked+protected variables are available on it, and add required reviewers/approvers to the `production` GitLab environment so the manual deploy gate is enforced.

7. **First deploy**: push to `main`, let `test` and `build` run, then manually trigger `deploy` from the GitLab pipeline UI. Flyway runs migrations on container startup — the health check already retries for up to 150s; if your migrations take longer, increase the retry loop in `deploy/deploy.sh`.

8. Resolve the "assumed" items above (profile name, health endpoint, nginx/proxy decision, registry path, VM baseline) — confirm or correct each one before treating this pipeline as production-ready.

Once confirmed, we can do a dry run: commit the pipeline to a branch and watch the first run together.
