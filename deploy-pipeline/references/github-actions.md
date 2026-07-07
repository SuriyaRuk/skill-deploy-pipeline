# GitHub Actions

## Keep steps current — do this before generating

The action versions pinned in the skeleton below age. When generating, verify the latest stable **major** version of every action used (`actions/checkout`, `docker/login-action`, `docker/build-push-action`, `actions/upload-artifact`, …) — check the action's GitHub releases page or marketplace via web search if available — and pin to that. Majors, not SHAs or `latest`. Note behavior changes in new majors (e.g. `actions/checkout@v6` requires passing `token: ${{ secrets.GITHUB_TOKEN }}` explicitly for authenticated operations). If you cannot verify, use the skeleton's pins and tell the user to confirm they're current.

## Skeleton (Docker method)

```yaml
name: deploy
on:
  push:
    branches: [main]          # per-environment branch from interview

concurrency:
  group: deploy-${{ github.ref }}
  cancel-in-progress: false   # let a running deploy finish; queue the next

env:
  IMAGE: ghcr.io/${{ github.repository }}

jobs:
  test:                        # only if the user chose a test stage
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      # Spring: mvn -B test | gradle test    React: npm ci && npm test

  build:
    runs-on: ubuntu-latest
    needs: [test]              # drop if no test stage
    permissions: { contents: read, packages: write }
    steps:
      - uses: actions/checkout@v6
      - uses: docker/login-action@v4
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - uses: docker/build-push-action@v7
        with:
          push: true
          tags: |
            ${{ env.IMAGE }}:${{ github.sha }}
            ${{ env.IMAGE }}:latest
          build-args: |
            VITE_API_URL=${{ vars.API_URL }}   # React only, per environment

  deploy:
    runs-on: ubuntu-latest
    needs: [build]
    permissions: { contents: read, packages: read }   # lets GITHUB_TOKEN pull from GHCR
    environment: production    # manual mode: add required reviewers on this environment
    steps:
      - uses: actions/checkout@v6
      - name: Setup SSH
        run: |
          mkdir -p ~/.ssh
          echo "${{ secrets.SSH_PRIVATE_KEY }}" > ~/.ssh/id_ed25519 && chmod 600 ~/.ssh/id_ed25519
          echo "${{ secrets.SSH_KNOWN_HOSTS }}" >> ~/.ssh/known_hosts
      - name: Deploy
        run: |
          ssh -p ${{ vars.SSH_PORT }} ${{ vars.SSH_USER }}@${{ vars.VM_HOST }} \
            "mkdir -p ${{ vars.DEPLOY_PATH }}"   # first deploy on a fresh VM; never deletes existing content
          scp -P ${{ vars.SSH_PORT }} docker-compose.yml deploy/deploy.sh \
            ${{ vars.SSH_USER }}@${{ vars.VM_HOST }}:${{ vars.DEPLOY_PATH }}/
          # GHCR login on the VM with the workflow's ephemeral GITHUB_TOKEN — no PAT stored on the VM
          echo "${{ secrets.GITHUB_TOKEN }}" | ssh -p ${{ vars.SSH_PORT }} ${{ vars.SSH_USER }}@${{ vars.VM_HOST }} \
            "docker login ghcr.io -u ${{ github.actor }} --password-stdin"
          ssh -p ${{ vars.SSH_PORT }} ${{ vars.SSH_USER }}@${{ vars.VM_HOST }} \
            "cd ${{ vars.DEPLOY_PATH }} && IMAGE_TAG=${{ github.sha }} bash deploy.sh"
```

## Key points

- **Manual vs auto**: auto = plain `push` trigger. Manual = keep the trigger but attach `environment:` with required reviewers (Settings → Environments), or use `workflow_dispatch` for fully hand-run deploys. Prefer environments — they keep history and approvals visible.
- **GHCR auth — no PAT anywhere**: CI pushes with `GITHUB_TOKEN` (`packages: write` on the build job). The VM pull also uses `GITHUB_TOKEN`: the deploy job (`packages: read`) pipes it into `docker login` over ssh each deploy. The token is ephemeral (expires with the job) and scoped to the repo — leak damage is minimal. Caveats: if the package inherits permissions from a private repo the token may also need repo access granted to the package; and because the token dies with the job, any pull *outside* a workflow run (manual `compose pull` on the VM) needs a PAT/bot token as fallback — mention this in the checklist only if the user asks for manual pulls.
- **Secrets vs vars**: secrets for `SSH_PRIVATE_KEY`, `SSH_KNOWN_HOSTS`; repository/environment *variables* for non-sensitive `VM_HOST`, `SSH_USER`, `SSH_PORT`, `DEPLOY_PATH`, `API_URL`. Per-environment values live on the environment, not the repo.
- **known_hosts**: generate once with `ssh-keyscan -p <port> <vm-ip>` and store the output as the `SSH_KNOWN_HOSTS` secret. Never `StrictHostKeyChecking=no`.
- **Multiple environments**: one job per environment with its own `environment:` and branch condition, or a reusable workflow taking env inputs. Keep the same build; deploy jobs differ only in variables.
- **SSH-method (non-docker)** variant: replace the build job's docker steps with the actual build (`mvn -B package` / `npm run build`), upload the artifact (`actions/upload-artifact`), and in deploy rsync the artifact to the VM release dir — see `references/deploy-ssh.md`.
