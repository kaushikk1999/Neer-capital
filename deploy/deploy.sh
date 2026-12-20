#!/usr/bin/env bash
# Usage, on the server: /opt/neer/deploy.sh ghcr.io/<owner>/<repo>:<tag>
# Pass an older tag to roll back (database migrations are not reversed).
set -euo pipefail
cd "$(dirname "$0")"
export IMAGE="${1:?usage: deploy.sh <image>}"

docker compose --profile tools pull --quiet
docker compose run --rm migrate
docker compose up -d --wait --wait-timeout 180 --remove-orphans
# Caddyfile is a bind mount, so a changed file needs an explicit reload.
docker compose exec -T caddy caddy reload --config /etc/caddy/Caddyfile
echo "$IMAGE" > current-image
docker image prune -af --filter "until=168h" >/dev/null
echo "Deployed $IMAGE"
