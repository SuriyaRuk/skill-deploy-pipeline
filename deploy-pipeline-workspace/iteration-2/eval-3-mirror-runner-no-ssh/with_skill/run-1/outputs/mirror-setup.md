# Mirror setup: GitHub (primary) -> GitLab (runs CI)

Pattern used: **GitHub hosts the code, GitLab runs CI.** GitHub stays where developers
push/PR (existing Spring Boot repo). Every commit is mirrored to a GitLab project, and
`.gitlab-ci.yml` in that same repo content is what actually executes — test, build,
deploy. GitHub Actions in this repo is mirror-only (`.github/workflows/mirror.yml`) and
must never also build/deploy, or the same commit would deploy twice.

## Why push-workflow instead of GitLab's built-in pull mirror

GitLab's built-in **pull mirroring** (GitLab repo periodically pulls from GitHub) requires
GitLab Premium/Ultimate. On GitLab Free, use a **push workflow** on the GitHub side
instead: GitHub Actions pushes to GitLab on every commit. This is what's implemented here.

ASSUMED: which GitLab tier the company has was not stated. If the company's GitLab is
Premium/Ultimate (self-managed or SaaS), the built-in pull mirror is simpler and removes
the need for the `GITLAB_TOKEN` secret on GitHub — ask and switch if so:
GitLab project -> Settings -> Repository -> Mirroring repositories -> URL
`https://<gh-user>@github.com/<owner>/<repo>.git`, direction **Pull**.

## Steps (push-workflow, GitHub -> GitLab)

1. **Create the empty GitLab project** (e.g. `mycorp/api`) that will be the mirror /
   CI-runner side. ASSUMED namespace `mycorp/api` in the generated files — replace with
   the real GitLab group/project path.
2. **Create a GitLab access token** with `write_repository` scope (Project Access Token,
   or a bot/service-account Personal Access Token) so GitHub can push to it.
3. **Store that token as a GitHub Actions secret** named `GITLAB_TOKEN`
   (repo Settings -> Secrets and variables -> Actions -> New repository secret).
4. **Commit `.github/workflows/mirror.yml`** (generated in this delivery) to the GitHub
   repo — it force-pushes all branches and tags to GitLab on every push.
5. **Commit `.gitlab-ci.yml`** (also generated here) to the same repo content, so it
   arrives on the GitLab side via the mirror push. GitLab auto-detects it and runs the
   pipeline defined there.
6. **Disable/leave empty any GitLab CI config triggered independently** — there should be
   exactly one pipeline definition (`.gitlab-ci.yml`), and it only exists because it's
   part of the mirrored repo content, not configured separately in the GitLab UI.
7. **Confirm nothing builds/deploys from the GitHub side** — `mirror.yml` is the only
   GitHub workflow in this repo. Do not add a second one that runs `mvn test`/docker
   build/deploy — that would run CI twice for the same commit (once via GitHub Actions,
   once via the GitLab mirror), against the same VM.

## Where to open PRs / MRs

GitHub is authoritative — open PRs there. The GitLab project is a CI executor + mirror
only; treat any MRs opened directly on GitLab as throwaway, since the next push from
GitHub force-pushes over it (`git push --force`).

## Token hygiene

- `GITLAB_TOKEN` (GitHub secret): expires per GitLab's token policy — calendar the
  renewal, a silent expiry breaks the mirror and CI stops updating without an obvious
  error at first (GitHub Actions run "succeeds" at pushing... until the token dies, then
  the mirror job itself fails loudly — watch for that failure notification).
- Rotate the token if it's ever exposed in logs; it only grants push to this one project.
