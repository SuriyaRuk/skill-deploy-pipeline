#!/usr/bin/env bash
# Docker deploy with health check, rollback, and image retention (keep 3 versions).
# Run on the VM from /opt/api as:  IMAGE_TAG=<sha> bash deploy.sh
# Invoked by the GitLab deploy job, which runs directly on this VM via the
# self-hosted runner (tag vm-prod) — no SSH involved.
set -euo pipefail

cd "$(dirname "$0")"
IMAGE_REPO="registry.gitlab.com/<gitlab-group>/api"   # replace <gitlab-group> once known
HEALTH_URL="http://127.0.0.1:9090/"                    # switch to .../actuator/health once
                                                        # spring-boot-starter-actuator is added
                                                        # (see checklist.md)
KEEP_IMAGES=3
LAST_GOOD_FILE=".last_good_sha"

: "${IMAGE_TAG:?IMAGE_TAG (commit SHA) is required}"

health_check() {
  for i in $(seq 1 30); do
    if curl -fsS "$HEALTH_URL" > /dev/null 2>&1; then return 0; fi
    sleep 5
  done
  return 1
}

deploy() {
  IMAGE_TAG="$1" docker compose pull
  IMAGE_TAG="$1" docker compose up -d
}

echo ">>> deploying $IMAGE_REPO:$IMAGE_TAG"
deploy "$IMAGE_TAG"

if health_check; then
  echo "$IMAGE_TAG" > "$LAST_GOOD_FILE"
  echo ">>> deploy OK"
else
  echo "!!! health check failed" >&2
  if [[ -f "$LAST_GOOD_FILE" ]]; then
    LAST_GOOD=$(cat "$LAST_GOOD_FILE")
    echo "!!! rolling back to $LAST_GOOD" >&2
    deploy "$LAST_GOOD"
  fi
  exit 1
fi

# Retention: keep newest 3 images of this repo, remove the rest
docker images "$IMAGE_REPO" --format '{{.Tag}} {{.CreatedAt}}' \
  | grep -v '^latest ' | sort -k2 -r | awk -v keep="$KEEP_IMAGES" 'NR>keep {print $1}' \
  | xargs -r -I{} docker rmi "$IMAGE_REPO:{}" 2>/dev/null || true
