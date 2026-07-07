# GitHub ↔ GitLab Mirror

Goal: one **primary** repo where developers push and CI runs; the other side is a synced backup. CI must run on exactly one side — running both would deploy twice.

## Ask the user which side is primary, then:

**GitLab primary → GitHub mirror (push mirror, built-in)**
1. GitHub: create an empty repo + a PAT with `repo` scope.
2. GitLab: Settings → Repository → Mirroring repositories → URL `https://<gh-user>@github.com/<owner>/<repo>.git`, direction **Push**, password = PAT.
3. GitLab CI runs normally; GitHub side has no workflows (or guard them with `if: false`).

**GitHub primary → GitLab (pull mirror needs Premium — use a push workflow instead on free tier)**
1. GitLab: create empty repo + PAT (`write_repository`).
2. GitHub: add a small workflow that pushes on every commit:
```yaml
name: mirror
on: { push: { branches: ['**'] } }
jobs:
  mirror:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0 }
      - run: |
          git push --force --all https://oauth2:${{ secrets.GITLAB_TOKEN }}@gitlab.com/<group>/<repo>.git
          git push --force --tags https://oauth2:${{ secrets.GITLAB_TOKEN }}@gitlab.com/<group>/<repo>.git
```
3. Disable GitLab CI on the mirror (Settings → CI/CD → disable pipelines) unless the user deliberately wants GitLab CI to be the executor (pattern below).

## Pattern: GitHub hosts code, GitLab runs CI

Valid combination (the user may ask for it): mirror GitHub → GitLab as above, enable pipelines only on GitLab, and put `.gitlab-ci.yml` in the repo. GitHub Actions stays empty except the mirror workflow. Deploy secrets then live in GitLab only.

## Checklist additions

- Note in the final checklist which side is authoritative and that PRs/MRs should only be opened there.
- Mirror tokens expire — remind the user to calendar the renewal.
