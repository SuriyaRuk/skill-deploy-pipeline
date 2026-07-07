#!/usr/bin/env bash
#
# Registers THIS VM as a project-scoped GitLab Runner with the "shell"
# executor, so CI/CD jobs (test/build/dockerize/deploy/cleanup) execute
# as local shell commands directly on the machine that also hosts the app.
# That is what removes the need for CI to ever SSH into the box.
#
# Get the token from: GitLab project > Settings > CI/CD > Runners
#   - New GitLab (>=16.something): "Create project runner" gives you an
#     authentication token that starts with "glrt-".
#   - Older GitLab: use the legacy registration token shown on that page.
# Either kind works with `gitlab-runner register --token ...`.
#
# Usage: register-runner.sh <gitlab-url> <token>
#   e.g.  register-runner.sh https://gitlab.mycorp.co.th glrt-xxxxxxxxxxxx

set -euo pipefail

GITLAB_URL="${1:?Usage: register-runner.sh <gitlab-url> <token>}"
TOKEN="${2:?Usage: register-runner.sh <gitlab-url> <token>}"

gitlab-runner register \
  --non-interactive \
  --url "$GITLAB_URL" \
  --token "$TOKEN" \
  --executor "shell" \
  --tag-list "prod-vm-shell,api" \
  --run-untagged="false" \
  --locked="true" \
  --description "api.mycorp.co.th production VM (shell executor, no inbound SSH)"

gitlab-runner start
systemctl enable gitlab-runner

echo
echo "Runner registered and started."
echo "Verify it shows up (green/online) under GitLab > Settings > CI/CD > Runners."
echo "Make sure .gitlab-ci.yml jobs use 'tags: [prod-vm-shell]' (already set as the pipeline default)."
