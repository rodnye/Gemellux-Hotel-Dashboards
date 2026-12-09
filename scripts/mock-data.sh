#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
name="gemellux-mock-$$"

docker run -d --rm --name "$name" \
    -e POSTGRES_USER=gemellux -e POSTGRES_PASSWORD=gemellux -e POSTGRES_DB=gemelluxdb \
    -v "$root/scripts:/scripts:ro" \
    postgres:18 >/dev/null
trap 'docker stop "$name" >/dev/null' EXIT

until docker exec "$name" pg_isready -U gemellux -d gemelluxdb -q; do sleep 1; done
sleep 2
until docker exec "$name" pg_isready -U gemellux -d gemelluxdb -q; do sleep 1; done

docker exec "$name" psql -U gemellux -d gemelluxdb -v ON_ERROR_STOP=1 -q -f /scripts/mock-data.sql
docker exec "$name" pg_dump -U gemellux -d gemelluxdb -Fc > "$root/db/gemelluxdb.backup"

echo "db/gemelluxdb.backup regenerated"
