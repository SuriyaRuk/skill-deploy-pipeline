#!/usr/bin/env bash
#
# Keeps only the last KEEP releases on disk and the last KEEP docker images,
# so /opt/api/releases and `docker images api` don't grow unbounded while
# still leaving a rollback window (see rollback.sh).
#
# Runs as the last stage of the pipeline, on the same VM/runner.

set -euo pipefail

DEPLOY_PATH="/opt/api"
RELEASES_DIR="$DEPLOY_PATH/releases"
VERSIONS_FILE="$DEPLOY_PATH/deployed_versions.txt"
IMAGE_NAME="api"
KEEP=3

echo "==> Cleaning up old releases in $RELEASES_DIR (keeping last $KEEP)"

KEEP_LIST=""
if [ -f "$VERSIONS_FILE" ]; then
  KEEP_LIST="$(head -n "$KEEP" "$VERSIONS_FILE")"
fi

if [ -d "$RELEASES_DIR" ]; then
  for dir in "$RELEASES_DIR"/*/; do
    [ -d "$dir" ] || continue
    ver="$(basename "$dir")"
    if ! grep -qFx "$ver" <<< "$KEEP_LIST"; then
      echo "  removing old release dir: $ver"
      rm -rf "$dir"
    fi
  done
fi

echo "==> Pruning old '$IMAGE_NAME' docker images (keeping $KEEP most recent)"
docker images "$IMAGE_NAME" --format '{{.ID}}\t{{.CreatedAt}}' \
  | sort -k2 -r \
  | awk -v keep="$KEEP" 'NR>keep {print $1}' \
  | sort -u \
  | while read -r id; do
      [ -n "$id" ] && docker rmi -f "$id" 2>/dev/null || true
    done

docker image prune -f --filter "dangling=true" >/dev/null 2>&1 || true

echo "==> Cleanup complete. Current releases:"
ls -1 "$RELEASES_DIR" 2>/dev/null || echo "  (none)"
echo "==> Current images:"
docker images "$IMAGE_NAME"
