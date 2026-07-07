#!/usr/bin/env bash
#
# Runs at the end of the GitLab CI "deploy" stage, directly on the VM
# (self-hosted runner, shell executor - this IS the target machine, so
# no SSH/remote hop is involved).
#
# Usage: deploy.sh <version-tag>   (CI passes $CI_COMMIT_SHORT_SHA)
#
# Layout on disk:
#   /opt/api/releases/<version>/   -> docker-compose.yml + .env + .env.runtime
#   /opt/api/current                -> symlink to the active release dir
#   /opt/api/deployed_versions.txt  -> history, newest first, capped at 3
#
# On health-check failure this script automatically flips "current" back
# to the previous working version and exits non-zero (pipeline fails).

set -euo pipefail

VERSION="${1:?Usage: deploy.sh <version-tag>}"
PROJECT_DIR="${CI_PROJECT_DIR:-$(pwd)}"

DEPLOY_PATH="/opt/api"
RELEASES_DIR="$DEPLOY_PATH/releases"
CURRENT_LINK="$DEPLOY_PATH/current"
VERSIONS_FILE="$DEPLOY_PATH/deployed_versions.txt"
RUNTIME_ENV="$DEPLOY_PATH/.env.runtime"
KEEP_VERSIONS=3
HEALTH_URL="http://127.0.0.1:9090/actuator/health"
HEALTH_RETRIES=10
HEALTH_INTERVAL=3

RELEASE_DIR="$RELEASES_DIR/$VERSION"

echo "==> Preparing release $VERSION at $RELEASE_DIR"
mkdir -p "$RELEASE_DIR" "$DEPLOY_PATH/logs"
cp "$PROJECT_DIR/deploy/docker-compose.yml" "$RELEASE_DIR/docker-compose.yml"

if [ -f "$RUNTIME_ENV" ]; then
  cp "$RUNTIME_ENV" "$RELEASE_DIR/.env.runtime"
else
  echo "WARNING: $RUNTIME_ENV not found on host - creating an empty one."
  echo "         Populate it from deploy/.env.runtime.example before first real deploy."
  touch "$RELEASE_DIR/.env.runtime"
fi

echo "IMAGE_TAG=$VERSION" > "$RELEASE_DIR/.env"

PREVIOUS_VERSION=""
if [ -L "$CURRENT_LINK" ] && [ -e "$CURRENT_LINK" ]; then
  PREVIOUS_VERSION="$(basename "$(readlink -f "$CURRENT_LINK")")"
fi

echo "==> Switching current -> $VERSION (previous: ${PREVIOUS_VERSION:-none})"
ln -sfn "$RELEASE_DIR" "$CURRENT_LINK"

cd "$CURRENT_LINK"
docker compose up -d

echo "==> Health check: $HEALTH_URL"
attempt=0
until curl -fsS "$HEALTH_URL" 2>/dev/null | grep -q '"status":"UP"'; do
  attempt=$((attempt + 1))
  if [ "$attempt" -ge "$HEALTH_RETRIES" ]; then
    echo "!!! Health check failed after $HEALTH_RETRIES attempts"
    if [ -n "$PREVIOUS_VERSION" ]; then
      echo "==> Auto-rolling back to $PREVIOUS_VERSION"
      ln -sfn "$RELEASES_DIR/$PREVIOUS_VERSION" "$CURRENT_LINK"
      cd "$CURRENT_LINK"
      docker compose up -d
    else
      echo "!!! No previous version to roll back to - manual intervention needed."
    fi
    exit 1
  fi
  sleep "$HEALTH_INTERVAL"
done

echo "==> Health check passed for $VERSION"

# Record version history: newest first, unique, capped at KEEP_VERSIONS.
{
  echo "$VERSION"
  if [ -f "$VERSIONS_FILE" ]; then
    grep -vFx "$VERSION" "$VERSIONS_FILE" || true
  fi
} | head -n "$KEEP_VERSIONS" > "$VERSIONS_FILE.tmp"
mv "$VERSIONS_FILE.tmp" "$VERSIONS_FILE"

echo "==> Deploy of $VERSION complete. History:"
cat "$VERSIONS_FILE"
