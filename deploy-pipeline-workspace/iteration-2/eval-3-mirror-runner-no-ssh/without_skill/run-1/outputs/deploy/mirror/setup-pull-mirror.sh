#!/usr/bin/env bash
#
# One-time helper to configure GitLab's built-in "Pull Mirroring" so this
# GitLab project automatically stays in sync with the existing GitHub repo
# (devs keep pushing to GitHub; GitLab mirrors it and runs the pipeline).
#
# This is a thin wrapper around the GitLab API - the same thing can be done
# by hand in GitLab: Project > Settings > Repository > Mirroring repositories.
#
# Requirements:
#   - A GitLab personal/project access token with "api" scope, exported as
#     GITLAB_TOKEN.
#   - If the GitHub repo is private, a GitHub PAT with at least "repo:read".
#
# Usage:
#   export GITLAB_TOKEN=xxxx
#   deploy/mirror/setup-pull-mirror.sh <gitlab-host> <gitlab-project-id> <github-owner/repo> [github-token]
#
# Example:
#   export GITLAB_TOKEN=glpat-xxxxxxxx
#   deploy/mirror/setup-pull-mirror.sh gitlab.mycorp.co.th 4821 myorg/api ghp_xxxxxxxx

set -euo pipefail

GITLAB_HOST="${1:?gitlab host, e.g. gitlab.mycorp.co.th}"
PROJECT_ID="${2:?gitlab numeric project id}"
GITHUB_REPO="${3:?github owner/repo, e.g. myorg/api}"
GITHUB_TOKEN="${4:-}"

: "${GITLAB_TOKEN:?export GITLAB_TOKEN=<personal/project access token with api scope>}"

if [ -n "$GITHUB_TOKEN" ]; then
  IMPORT_URL="https://${GITHUB_TOKEN}@github.com/${GITHUB_REPO}.git"
else
  IMPORT_URL="https://github.com/${GITHUB_REPO}.git"
fi

curl --fail --request PUT \
  --header "PRIVATE-TOKEN: ${GITLAB_TOKEN}" \
  --url "https://${GITLAB_HOST}/api/v4/projects/${PROJECT_ID}" \
  --data-urlencode "import_url=${IMPORT_URL}" \
  --data-urlencode "mirror=true" \
  --data-urlencode "mirror_trigger_builds=true" \
  --data-urlencode "only_mirror_protected_branches=false"

echo
echo "Pull mirror configured for project ${PROJECT_ID} <- github.com/${GITHUB_REPO}"
echo "Verify under: https://${GITLAB_HOST}/<namespace>/<project>/-/settings/repository (Mirroring repositories section)"
echo "GitLab polls GitHub periodically; you can also force an immediate sync with:"
echo "  curl --request POST --header \"PRIVATE-TOKEN: \$GITLAB_TOKEN\" \\"
echo "    \"https://${GITLAB_HOST}/api/v4/projects/${PROJECT_ID}/mirror/pull\""
echo
echo "IMPORTANT: make sure 'release' is a protected branch in GitLab and that"
echo "'Trigger pipelines for mirror updates' stays enabled, so every mirrored"
echo "push to 'release' kicks off .gitlab-ci.yml automatically."
