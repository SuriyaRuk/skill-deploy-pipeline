# Deploy pipeline checklist — "api" (Spring Boot)

## Decision summary (please confirm)

This run could not ask follow-up questions, so every value below is either taken
directly from the request or explicitly marked **ASSUMED**. Nothing marked ASSUMED was
acted on silently — it's called out here and inline in the generated files. Please
review before the first real deploy.

| Item | Value | Source |
|---|---|---|
| App | Spring Boot, Java 17, plain Maven, app name `api` | given |
| Git platform | Mirrored: GitHub (primary, where devs push/PR) -> GitLab (runs CI) | given |
| Mirror direction | GitHub -> GitLab, push workflow (`.github/workflows/mirror.yml`) | given ("บริษัทให้ใช้ gitlab ci เป็นตัวรัน pipeline") |
| GitLab tier for mirroring | **ASSUMED** GitLab Free -> used push-workflow, not built-in pull mirror (Premium+ only) | assumed — please confirm; see mirror-setup.md for the pull-mirror alternative |
| GitLab namespace/project path | **ASSUMED** `mycorp/api` (placeholder in mirror.yml / registry image references via `$CI_REGISTRY_IMAGE`) | assumed — please confirm actual path |
| Deploy method | Self-hosted GitLab Runner on the VM, tag `vm-prod`, shell executor — no ssh/scp anywhere in the pipeline | given ("ไม่อยากเปิด ssh จากภายนอกเลย") |
| Build location | **ASSUMED** GitLab.com shared runners for `test`/`build`; only `deploy` targets the VM runner | assumed — please confirm shared runners are available, or point to a build box |
| VM OS | Ubuntu | given |
| Domain | `api.mycorp.co.th` | given |
| Deploy path | `/opt/api` | given |
| Port binding | `127.0.0.1:9090:8080` (loopback only) | given |
| Reverse proxy | **ASSUMED** nginx on the VM fronts the app (TLS via certbot) | assumed — please confirm yes/no, and whether the VM already has another gateway (Kong/Traefik/Caddy) instead |
| Deploy branch / trigger | `release`, **auto** (deploy on push, no manual gate) | given |
| Environments | **ASSUMED** production only (no staging mentioned) | assumed — please confirm |
| Test stage | `mvn -B test` (plain Maven, `src/test` confirmed to exist) | given |
| Image retention | Keep 3 versions, prune the rest | given |
| Spring profile name | **ASSUMED** `prod` — `SPRING_PROFILES_ACTIVE=prod` in `.env.example` | assumed — please confirm the actual profile name and that `application-prod.yml` (or equivalent) exists |
| Health check endpoint | **ASSUMED** `/actuator/health` (i.e. `spring-boot-starter-actuator` is a dependency) | assumed — please confirm; if actuator is NOT present, change `HEALTH_URL` in `deploy/deploy.sh` to `http://127.0.0.1:9090/` or another known-good endpoint |
| Database | **ASSUMED** none — not mentioned in the request; no DB service in `docker-compose.yml` | assumed — please confirm the app doesn't need one, or say the word and a `db:` service + `.env` entries get added |
| VM bootstrap components | **ASSUMED** docker, nginx, certbot, ufw, fail2ban, deploy user (`setup-vm.sh` generated with these) | assumed — please confirm the selection, or say "VM already prepared" to skip |
| SSH exposure | Deliberately **zero** — no SSH port opened in `ufw`, no deploy key generated. Initial VM bootstrap and runner registration must happen over an out-of-band channel (cloud console, VPN) never through public SSH | given, made explicit in `setup-vm.sh` |

## Manual steps left

1. **CI variables to create in GitLab** (Project -> Settings -> CI/CD -> Variables — mark
   masked + protected, scoped to the `release` protected branch/environment):
   - None required for the build job itself — `$CI_REGISTRY_USER` / `$CI_REGISTRY_PASSWORD`
     / `$CI_REGISTRY_IMAGE` are provided automatically by GitLab.
   - If the app needs external config beyond `.env` on the VM, add those as protected
     variables here instead of committing them.

2. **GitHub Actions secret**: `GITLAB_TOKEN` — a GitLab access token scoped
   `write_repository`, used by `.github/workflows/mirror.yml` to push commits to the
   GitLab mirror. See `mirror-setup.md`.

3. **Registry pull credential on the VM** — one-time `docker login` using a **GitLab
   deploy token** (Project -> Settings -> Repository -> Deploy tokens, scope
   `read_registry`). Persisted in `~/.docker/config.json` for the runner/deploy user;
   the pipeline never re-sends it.

4. **Create `.env` on the VM** at `/opt/api/.env` from `.env.example` — `chmod 600`,
   owned by the deploy/runner user. Confirm the Spring profile name and health endpoint
   assumptions above before filling it in.

5. **Register the self-hosted runner** on the VM and lock it down (tag `vm-prod`,
   Protected ON, no untagged jobs) — full steps in `runner-setup.md`. This is what
   removes the need for SSH entirely.

6. **Run `setup-vm.sh`** (adjust the ASSUMED component list first if it doesn't match
   what's wanted), point DNS for `api.mycorp.co.th` at the VM, then run
   `certbot --nginx -d api.mycorp.co.th` for TLS once DNS resolves.

7. **Protect the `release` branch** in both GitHub (so only maintainers can push/merge
   — this is what the mirror carries forward) and in GitLab (Settings -> Repository ->
   Protected branches), and confirm the `vm-prod` runner is marked Protected so it only
   picks up jobs from that branch.

8. **Verify no double-deploy path exists**: GitHub Actions in this repo must contain only
   `mirror.yml` — no build/deploy workflow — since GitLab is the sole CI executor.

## Rollback & retention (already implemented, verify in practice)

- `deploy/deploy.sh` health-checks the new container after `docker compose up -d`; on
  failure it redeploys the last known-good SHA (from `.last_good_sha`) and exits
  non-zero so the GitLab pipeline shows the deploy as failed.
- Image retention keeps the newest 3 tagged images per the `$CI_REGISTRY_IMAGE` repo and
  removes older ones (never a blanket `prune -a`).

## Dry run

Once the above is done: push a small commit to `release` on GitHub, watch it mirror to
GitLab (`mirror` workflow), then watch the GitLab pipeline (`test` -> `build` -> `deploy`)
run — the `deploy` job should execute on the VM runner with zero SSH/SCP steps in its log.
Confirm `curl https://api.mycorp.co.th/` (or the actuator health path) responds after the
job finishes, and confirm `docker images "$CI_REGISTRY_IMAGE"` on the VM shows at most 3
tagged versions plus `latest`.
