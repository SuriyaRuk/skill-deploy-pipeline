# Self-hosted GitLab Runner on the VM (no inbound SSH required)

The runner lives on the VM itself and executes the `deploy` job locally — this is what
lets the pipeline reach the VM with **zero inbound SSH**. `test` and `build` run on
GitLab's own shared/hosted runners (recommended: keep heavy Maven/Docker builds off the
production VM); only the `deploy` stage is tagged to run on the VM's runner.

ASSUMED: GitLab.com SaaS shared runners are available for `test`/`build`. If the company
runs a self-managed GitLab instance without shared runners configured, those two stages
also need a runner (can be a separate build box, or — less ideal — the same VM with a
second, differently-tagged runner). Confirm which applies.

## Install (Ubuntu VM)

Run these once, over out-of-band access (cloud console / VPN — not public SSH):

```bash
curl -L "https://packages.gitlab.com/install/repositories/runner/gitlab-runner/script.deb.sh" | sudo bash
sudo apt install gitlab-runner
sudo gitlab-runner register
```

`register` prompts for:
- **GitLab instance URL** — the company's GitLab (e.g. `https://gitlab.com/`).
- **Registration token** — from the GitLab project (or group) -> Settings -> CI/CD ->
  Runners -> "New project runner" (modern token-per-runner flow) or the legacy
  registration token, depending on GitLab version.
- **Executor** — choose **`shell`** (deploy job just runs `cp`/`docker compose`
  directly on the VM; no need for `docker` executor here since we're not containerizing
  the CI job itself, just running commands against the already-running Docker daemon).
- **Tags** — set to `vm-prod` (must match `tags: [vm-prod]` in `.gitlab-ci.yml`).

After registration, add the runner user to the `docker` group so it can run
`docker compose`:

```bash
sudo usermod -aG docker gitlab-runner
```

## Lock it down in the GitLab UI (Settings -> CI/CD -> Runners)

- **Tags**: `vm-prod` only — nothing else should schedule onto this runner.
- **Run untagged jobs**: OFF. If left on, any job without a matching tag could land here.
- **Protected**: ON. This restricts the runner to protected branches only. Combined with
  branch protection on `release` (see checklist.md item 6), this is the main guardrail
  that keeps arbitrary/untrusted pipelines off the VM.
- **Lock to current projects**: ON, scoped to this one project — don't share the runner
  across unrelated projects.

## Security — not optional (this runner has deploy access to production)

- **Never let this runner execute jobs from forks, external MRs, or unprotected
  branches.** A job here is effectively remote code execution on the production VM.
  With `Protected: ON` + `release` set as a protected branch, only pipelines on `release`
  (which only maintainers can push to / merge into) can use the `vm-prod` tag.
- Treat the runner's registration/authentication token as a secret equivalent to a
  deploy credential — anyone who can re-register or hijack it can run arbitrary shell
  commands on the VM as the runner user.
- Keep `gitlab-runner` updated: `sudo apt update && sudo apt upgrade gitlab-runner`.
- The VM still needs a one-time registry `docker login` (read-only deploy token) to pull
  images — see checklist.md item 3. This is separate from the runner's own auth token.
- Because there's no inbound SSH, if the runner service itself needs troubleshooting,
  access is via the same out-of-band channel used for bootstrap (console/VPN) — the CI
  pipeline is never the path for interactive access to the VM.
