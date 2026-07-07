---
name: deploy-pipeline
description: Set up complete CI/CD deploy pipelines for Java Spring Boot and React apps onto a Linux VM with a public IP, using GitHub Actions or GitLab CI (or both, mirrored). Generates pipeline YAML, Dockerfile and docker-compose (auto-created when missing), deploy scripts with rollback, nginx config, VM bootstrap script, and a secrets checklist. Use this skill whenever the user wants to deploy an app to a VM or server, set up CI/CD, GitHub Actions, GitLab CI, docker-based deployment, or nginx reverse proxy for Spring/React — even if they never say the word "pipeline" (e.g. "อยากเอาโปรเจกต์ขึ้น server", "deploy spring boot ไป vm", "ให้ push แล้ว deploy อัตโนมัติ").
---

# Deploy Pipeline

Guide the user from "I have a repo" to "push (or click) → app is live on the VM behind nginx". The skill works in five phases: **scan → interview → read references → generate → checklist**. Respond in the user's language (the interview below is listed in English; translate naturally).

Assume Spring backend and React frontend live in **separate repos with separate pipelines**. If the user has both, run this workflow per repo.

## Phase 1 — Scan the repo (if accessible)

Before asking anything, look at what already exists so you don't ask questions the repo can answer:

- Project type: `pom.xml` / `build.gradle` → Spring; `package.json` → React (check `vite` vs `react-scripts` for the env-var prefix later).
- Java version (`<java.version>`, toolchain) or Node version (`engines`, `.nvmrc`) → pick matching base images.
- `Dockerfile` / `docker-compose.yml` present? If missing, you will generate them (Phase 4). If present, keep them — don't overwrite; only suggest fixes if you see real problems (no multi-stage, unpinned base image, secrets baked in).
- Spring: list `application-<env>.yml|properties` files. Missing an env the user wants? Ask which existing file to copy as the starting point, create it, and point out what must change (DB URL, credentials — recommend env vars over hardcoding).
- Existing CI files (`.github/workflows/`, `.gitlab-ci.yml`) — extend rather than duplicate.

## Phase 2 — Interview

Ask in batches (use AskUserQuestion when available; put recommended defaults first). Skip anything Phase 1 already answered.

**Core rule: never invent a value the user didn't give — ask.** Branch names, ports, profile names, paths: a wrong guess here produces a pipeline that deploys the wrong thing to the wrong place. Defaults below are offered *as suggestions in the question*, not silently applied. Before Phase 4, echo back a one-screen decision summary (platform, method, branch→environment mapping, ports, deploy path, profile names, DB choice, proxy choice, retention) and get an explicit yes.

**Batch 1 — What & where**
1. App: Spring Boot, React, or both (separate repos)?
2. Git platform: GitHub, GitLab, or both mirrored? (If mirrored → one side is primary and runs CI; read `references/mirror-setup.md`.)
3. Deploy method: SSH + script / Docker (registry → VM pull) / self-hosted runner on the VM?
   - Recommend Docker for most cases; recommend self-hosted runner when the user doesn't want to expose SSH inbound.
3b. Reverse proxy: should this skill generate the VM nginx config, or does the user manage the proxy themselves / use another gateway (Kong, Traefik, Caddy)? If they handle it, generate no nginx config — just report which host port to point their proxy at.

**Batch 2 — VM details**
4. VM IP, SSH user, SSH port (default 22 — use the answer in every `ssh -p` / `scp -P` / rsync command you generate), domain name (or none → serve by IP).
4b. SSH key: does the user already have a deploy keypair to use, or should one be created? If creating, give the exact command (`ssh-keygen -t ed25519 -f deploy_key -C "ci-deploy" -N ""`) and where each half goes: private key → CI secret `SSH_PRIVATE_KEY`, public key → `authorized_keys` of the deploy user on the VM. If they have one, just map the halves the same way — never ask them to paste the private key into chat.
5. Deploy path on the VM for compose/artifacts (default `/opt/<app-name>`).
6. Exposed ports as `host:container` (defaults: Spring `8080:8080`, React/nginx `80:80`). If nginx on the VM fronts the app, recommend binding `127.0.0.1:PORT` so only nginx can reach it.

**Batch 3 — Flow**
7. Environments (prod only? +staging?), deploy branch per environment (e.g. `main` → prod), and trigger mode per environment: **auto** (deploy on push/merge) or **manual** (GitHub environment approval / GitLab `when: manual`). Spring: also confirm the profile name per environment — don't assume `prod`.
8. Test stage: first look at the repo — do tests actually exist (`src/test/` for Maven/Gradle, a `test` script in `package.json`)? Report what you found and ask whether to run them as a `test` stage. Derive the exact command from the repo (wrapper, script name, test framework) — don't assume `mvn test`. If no tests exist, say so and skip the stage rather than generating one that fails.
9. Database: create a new DB as a compose service on the VM (generate service + volume + healthcheck) or use an existing external DB (collect host/port/name; credentials go in `.env`)? Either way ask about schema migration (Flyway/Liquibase) — if used, it runs on app startup, note it in the checklist.

**Batch 4 — Ops**
10. VM bootstrap: does the user want a `setup-vm.sh`? Let them pick components: docker, nginx, certbot, ufw, deploy user, fail2ban — or none (VM already prepared).
11. How many old image versions to keep on the VM (default 3)? Deploy script prunes the rest.
12. Health checks: include them (container healthcheck + post-deploy check with rollback)? Default yes — but confirm the endpoint: Spring `/actuator/health` only if actuator is a dependency, otherwise ask what URL indicates healthy. If the user declines, deploy is fire-and-forget and rollback becomes manual — say so.

**Always close the interview with an open question**: "Does this pipeline need anything special, or anything you want changed/added beyond the standard template?" (extra steps like SonarQube/lint/notifications, custom build flags, company conventions, unusual VM layout, …). Fold the answer into generation — the templates are a starting point, not a limit.

## Phase 3 — Read only the relevant references

| Answer | Read |
|---|---|
| GitHub | `references/github-actions.md` |
| GitLab | `references/gitlab-ci.md` |
| Both mirrored | `references/mirror-setup.md` + the primary side's file |
| SSH + script | `references/deploy-ssh.md` |
| Docker | `references/deploy-docker.md` |
| Self-hosted runner | `references/deploy-runner.md` |
| Spring app | `references/spring.md` |
| React app | `references/react-nginx.md` |
| Always | `references/security.md` |

## Phase 4 — Generate

Fill the templates in `assets/` with the interview answers (placeholders look like `{{APP_NAME}}`). Produce:

- Pipeline file: `.github/workflows/deploy.yml` or `.gitlab-ci.yml` — stages `test` (optional) → `build` → `deploy`, concurrency guard, branch rules, manual gates where chosen.
- `Dockerfile` (only if missing): from `assets/Dockerfile.spring.template` or `assets/Dockerfile.react.template`, base images matched to the detected Java/Node version.
- `docker-compose.yml` (only if missing): app service with the chosen `host:container` ports, `env_file: .env`, optional DB service, image tag `${IMAGE_TAG}`.
- `deploy/deploy.sh`: ensure deploy path exists (`mkdir -p`, never delete/overwrite what's already there — `.env`, `dbdata/` survive every deploy) → sync compose → login registry → pull → up → health check → on failure roll back to the last good SHA tag; prune images beyond the retention count.
- Next.js wanting static HTML: also edit `next.config.*` (`output: 'export'`, build dir `out/`) — see `references/react-nginx.md`.
- `.env.example`: every runtime variable the app needs. The real `.env` is created by the user on the VM — never commit it.
- nginx config from `assets/nginx-spa-proxy.conf.template`: static React + SPA fallback, `/api` proxied to Spring on localhost.
- React: pass the Spring API URL per environment as a **build arg** (`VITE_API_URL` or `REACT_APP_API_URL` depending on toolchain) — it is baked in at build time, not runtime.
- `setup-vm.sh` with exactly the components chosen in Q10.
- Non-docker SSH method: systemd unit from `assets/spring.service.template` instead of compose.

Images are pushed to the platform's own registry: GitHub → GHCR, GitLab → GitLab Container Registry, tagged with the commit SHA plus `latest`.

## Phase 5 — Checklist (always end with this)

Give the user a short numbered list of the manual steps left, typically:

1. CI secrets/variables to create (name each one and where: GitHub Secrets / GitLab CI Variables, masked+protected).
2. Generate a deploy SSH keypair; public key → VM `authorized_keys`, private key → CI secret. Pin the VM host key into `known_hosts` (never `StrictHostKeyChecking=no`).
3. Registry pull credential: GHCR needs none — the deploy job logs the VM in with its ephemeral `GITHUB_TOKEN` every deploy. GitLab: deploy token (`read_registry`), one-time `docker login` on the VM.
4. Create `.env` on the VM at the deploy path from `.env.example`.
5. Run `setup-vm.sh` (if generated), point DNS at the VM, run certbot for TLS.
6. Protect the deploy branch; for manual environments, add required reviewers.

Then offer a dry run: commit the pipeline to a branch and watch the first run together.
