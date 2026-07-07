# Deploy method: self-hosted runner on the VM

The runner lives on the VM and executes the deploy job locally — no inbound SSH needed, port 22 can stay closed to the internet. Build can still happen on hosted runners (recommended: keep heavy builds off the VM); only the deploy job targets the VM runner.

## Install

**GitHub** (repo → Settings → Actions → Runners → New self-hosted runner): follow the generated `config.sh` command, then install as a service:
```bash
sudo ./svc.sh install && sudo ./svc.sh start
```
Label it (e.g. `vm-prod`) and target it: `runs-on: [self-hosted, vm-prod]`.

**GitLab**:
```bash
curl -L "https://packages.gitlab.com/install/repositories/runner/gitlab-runner/script.deb.sh" | sudo bash
sudo apt install gitlab-runner
sudo gitlab-runner register   # URL + registration token from Settings → CI/CD → Runners
```
Use the `shell` executor for compose-based deploys; tag it and set the deploy job's `tags: [vm-prod]`.

## Deploy job changes

Drop all ssh/scp — the job is already on the VM:
```yaml
deploy:
  runs-on: [self-hosted, vm-prod]        # GitHub
  steps:
    - uses: actions/checkout@v4
    - run: |
        cp docker-compose.yml deploy/deploy.sh {{DEPLOY_PATH}}/
        cd {{DEPLOY_PATH}} && IMAGE_TAG=$GITHUB_SHA bash deploy.sh
```
The runner user needs docker group membership (`sudo usermod -aG docker gitlab-runner` / the runner user).

## Security — this part is not optional

- **Never let the runner execute jobs from forks or public PRs** — that is remote code execution on the VM. GitHub: Settings → Actions → disable "Run workflows from fork pull requests"; keep the repo private if possible. GitLab: protected runner + protected branches only.
- Runner token = deploy access. Treat like a secret.
- The VM still needs registry pull credentials (`docker login`) as in `deploy-docker.md`.
- Keep the runner updated; it auto-updates on GitHub, `apt upgrade gitlab-runner` on GitLab.
