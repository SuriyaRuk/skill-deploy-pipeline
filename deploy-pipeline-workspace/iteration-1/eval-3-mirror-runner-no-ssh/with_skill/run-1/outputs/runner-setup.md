# GitLab self-hosted runner on the VM (no inbound SSH)

The `deploy` stage of `.gitlab-ci.yml` targets tag `vm-prod`, which only the
runner installed on the `api.mycorp.co.th` VM will have. That job then runs
**locally on the VM** — GitLab never connects into the VM over SSH, and the
VM's firewall (see `setup-vm.sh`) never opens port 22 to the internet.

`test` and `build` stay on GitLab's shared/hosted runners (they don't need
VM access — only `docker build`/`push` to the GitLab Container Registry).

## 1. Get the registration token

GitLab project → **Settings → CI/CD → Runners** → "New project runner" (or
use the legacy registration token shown on that page, depending on your
GitLab version). Copy the registration token/command shown there.

## 2. Install GitLab Runner on the Ubuntu VM

```bash
curl -L "https://packages.gitlab.com/install/repositories/runner/gitlab-runner/script.deb.sh" | sudo bash
sudo apt-get install gitlab-runner
```

## 3. Register it with the shell executor

```bash
sudo gitlab-runner register \
  --url "https://gitlab.com/" \
  --registration-token "<token from step 1>" \
  --executor "shell" \
  --tag-list "vm-prod" \
  --description "api-prod-vm"
```

- **Executor = `shell`**: the runner executes job scripts directly as an OS
  user on the VM (as opposed to spinning up a container) — this is what lets
  `docker compose` in `deploy.sh` talk to the VM's own Docker daemon.
- **Tag = `vm-prod`**: must match `tags: [vm-prod]` in the `deploy` job of
  `.gitlab-ci.yml`, or GitLab will never dispatch that job to this runner.

## 4. Give the runner's OS user Docker access

The runner runs jobs as the `gitlab-runner` system user (created automatically
by the package). It needs to be in the `docker` group to run
`docker compose pull/up`:

```bash
sudo usermod -aG docker gitlab-runner
sudo systemctl restart gitlab-runner
```

## 5. One-time registry login on the VM

The deploy job pulls images from the GitLab Container Registry. Log in once as
the `gitlab-runner` user so the credentials persist in
`~gitlab-runner/.docker/config.json` (the pipeline should not resend a
password on every deploy):

```bash
sudo -u gitlab-runner docker login registry.gitlab.com \
  -u <deploy-token-username> -p <deploy-token>
```

Create the deploy token at GitLab project → **Settings → Repository → Deploy
tokens**, scope `read_registry` (read-only — this credential should never be
able to push).

## 6. Lock the runner down

This runner has effective deploy access to production. Treat it accordingly:

- **Protect it**: in the runner's settings, enable "Run untagged jobs" = off,
  and "Protected" = on, so it only picks up jobs from **protected branches**
  (protect `release` in GitLab → Settings → Repository → Protected branches).
- **Never let it run jobs from forks or unprotected branches/MRs** — with the
  `shell` executor, a malicious pipeline definition is arbitrary code execution
  directly on the production VM.
- Keep `gitlab-runner` updated: `sudo apt-get update && sudo apt-get upgrade gitlab-runner`.

## 7. Verify

```bash
sudo gitlab-runner list
sudo gitlab-runner verify
```

Both should show the `api-prod-vm` runner as active and tagged `vm-prod`. A
push to `release` should now reach the `deploy` stage and execute on this
runner without any SSH connection ever being made.
