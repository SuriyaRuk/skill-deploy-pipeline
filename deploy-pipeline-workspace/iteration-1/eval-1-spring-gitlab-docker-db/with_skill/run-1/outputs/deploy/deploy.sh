#!/usr/bin/env bash
# Docker deploy with health check, rollback, and image retention.
# Run on the VM from /opt/orderapi as:  IMAGE_TAG=<sha> bash deploy.sh
set -euo pipefail

cd "$(dirname "$0")"
IMAGE_REPO="registry.gitlab.com/<GROUP>/<PROJECT>"   # replace with your $CI_REGISTRY_IMAGE path
HEALTH_URL="http://127.0.0.1:8080/actuator/health"
KEEP_IMAGES=3
LAST_GOOD_FILE=".last_good_sha"

: "${IMAGE_TAG:?IMAGE_TAG (commit SHA) is required}"

health_check() {
  # 40 retries * 5s = ~200s: first deploy also has to wait for Postgres to
  # become healthy and for Flyway migrations to run at app startup.
  for i in $(seq 1 40); do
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

# Retention: keep newest 3 images of this repo, remove the rest.
# Filtered by repo name, sorted by creation time — never `docker image prune -a`
# blindly, other services may run on this VM.
docker images "$IMAGE_REPO" --format '{{.Tag}} {{.CreatedAt}}' \
  | grep -v '^latest ' | sort -k2 -r | awk -v keep="$KEEP_IMAGES" 'NR>keep {print $1}' \
  | xargs -r -I{} docker rmi "$IMAGE_REPO:{}" 2>/dev/null || true
