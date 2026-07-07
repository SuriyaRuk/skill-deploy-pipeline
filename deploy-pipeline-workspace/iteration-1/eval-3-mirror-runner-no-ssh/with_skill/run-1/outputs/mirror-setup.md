# GitHub ↔ GitLab mirror setup

Situation: the "api" repo already lives on **GitHub**. Company policy requires
**GitLab CI** to be the pipeline runner. That means:

- **GitHub = primary.** Developers keep pushing / opening PRs here, same as today.
- **GitLab = CI executor only.** It receives a mirrored copy of every branch/tag
  and is where `.gitlab-ci.yml` actually runs (test → build → deploy).
- CI must run on exactly **one** side. GitHub Actions in this repo is mirror-only
  (`.github/workflows/mirror.yml`) — do not add build/deploy jobs there, or the
  app would deploy twice.

## One-time setup

1. **Create an empty project on GitLab**, e.g. `https://gitlab.com/<gitlab-group>/api`.
   Do not push anything to it manually — the mirror workflow does that.

2. **Generate a GitLab token with push rights**: GitLab → your user →
   Access Tokens (or the project's Settings → Repository → Access tokens),
   scope `write_repository`. Copy the token value once — GitLab won't show it again.

3. **Store it as a GitHub secret**: GitHub repo → Settings → Secrets and
   variables → Actions → New repository secret →
   name `GITLAB_TOKEN`, value = the token from step 2.

4. **Replace the placeholder** `<gitlab-group>` in
   `.github/workflows/mirror.yml`, `docker-compose.yml`, and `deploy/deploy.sh`
   with the real GitLab namespace/group that owns the `api` project.

5. **Enable pipelines on the GitLab side**: GitLab project → Settings → CI/CD →
   General pipelines → make sure "Pipelines" is enabled (it is by default) and
   that `.gitlab-ci.yml` is present at the repo root (already generated).

6. **Push once from GitHub** (or just merge this pipeline setup) — the `mirror`
   workflow force-pushes all branches and tags to GitLab, which then evaluates
   `.gitlab-ci.yml` and runs test → build → deploy on the `release` branch.

## Ongoing rules

- **Open PRs/MRs only on GitHub** — GitLab is a mirror target, not a place to
  edit code directly (any GitLab-side commits get overwritten by the next
  mirror push).
- **Do not add GitHub Actions workflows that build or deploy** — that would run
  the pipeline twice (once on each platform), which is exactly what this setup
  avoids.
- **`GITLAB_TOKEN` expires** (project/personal access tokens have an expiry
  date on GitLab). Put a calendar reminder before it lapses — an expired token
  makes the mirror workflow fail silently on every push until noticed.
- If GitHub Actions ever needs to be disabled entirely except for the mirror
  job, Settings → Actions → General → restrict to "Allow \<owner\> and select
  actions" or similar, so nobody accidentally adds a second deploy pipeline.
