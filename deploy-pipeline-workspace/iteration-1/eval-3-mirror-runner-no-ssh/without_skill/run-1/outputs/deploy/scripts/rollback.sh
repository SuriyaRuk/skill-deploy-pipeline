#!/usr/bin/env bash
#
# Manual rollback helper. Run directly on the VM (or as an on-demand /
# manual GitLab CI job using the same runner) if you need to roll back
# outside of the automatic health-check rollback in deploy.sh.
#
# Usage:
#   deploy/scripts/rollback.sh              # rollback to the previous version
#   deploy/scripts/rollback.sh <version>    # rollback to a specific version

set -euo pipefail

DEPLOY_PATH="/opt/api"
RELEASES_DIR="$DEPLOY_PATH/releases"
CURRENT_LINK="$DEPLOY_PATH/current"
VERSIONS_FILE="$DEPLOY_PATH/deployed_versions.txt"
HEALTH_URL="http://127.0.0.1:9090/actuator/health"

TARGET_VERSION="${1:-}"

if [ -z "$TARGET_VERSION" ]; then
  if [ ! -L "$CURRENT_LINK" ]; then
    echo "No current deployment found, cannot determine rollback target."
    exit 1
  fi
  CURRENT_VERSION="$(basename "$(readlink -f "$CURRENT_LINK")")"
  TARGET_VERSION="$(grep -vFx "$CURRENT_VERSION" "$VERSIONS_FILE" 2>/dev/null | head -n1 || true)"
fi

if [ -z "$TARGET_VERSION" ] || [ ! -d "$RELEASES_DIR/$TARGET_VERSION" ]; then
  echo "No valid rollback target found (tried: '${TARGET_VERSION:-<empty>}')."
  echo "Available releases:"
  ls -1 "$RELEASES_DIR" 2>/dev/null || echo "  (none)"
  exit 1
fi

echo "==> Rolling back to $TARGET_VERSION"
ln -sfn "$RELEASES_DIR/$TARGET_VERSION" "$CURRENT_LINK"
cd "$CURRENT_LINK"
docker compose up -d

sleep 5
if curl -fsS "$HEALTH_URL" 2>/dev/null | grep -q '"status":"UP"'; then
  echo "==> Rollback to $TARGET_VERSION successful"
else
  echo "!!! Rollback health check failed - manual intervention needed"
  exit 1
fi
