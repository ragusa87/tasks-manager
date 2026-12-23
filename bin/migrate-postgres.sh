#!/bin/bash
# Moves the database from the legacy `postgres_data` volume to the volume the
# compose file now declares (e.g. `postgres18_data`) with a dump/restore, as
# a major PostgreSQL upgrade cannot reuse the old data directory.
# No-op unless the old volume exists and the new one does not. The old volume
# is never modified, so a rollback is: revert the compose change.
set -euo pipefail

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
cd "$SCRIPT_DIR/.."

OLD_KEY="${OLD_KEY:-postgres_data}"
NEW_KEY="${NEW_KEY:-postgres18_data}"
DB_NAME="${DB_NAME:-tasks_processing}"
DB_USER="${DB_USER:-postgres}"
DUMPS_DIR="${DUMPS_DIR:-dumps}"

if ! grep -qx "$NEW_KEY" <<< "$(docker compose config --volumes)"; then
    echo "migrate-postgres: compose does not declare '$NEW_KEY', nothing to do."
    exit 0
fi

PROJECT=$(docker compose config | sed -n "s/^name: //p")
OLD_VOLUME="${PROJECT}_${OLD_KEY}"
NEW_VOLUME="${PROJECT}_${NEW_KEY}"

volume_exists() { docker volume inspect "$1" > /dev/null 2>&1; }

if volume_exists "$NEW_VOLUME"; then
    echo "migrate-postgres: $NEW_VOLUME already exists, nothing to do."
    exit 0
fi
if ! volume_exists "$OLD_VOLUME"; then
    echo "migrate-postgres: no legacy volume $OLD_VOLUME, nothing to do."
    exit 0
fi

mkdir -p "$DUMPS_DIR"
DUMP_FILE="$DUMPS_DIR/pg-migration_$(date +%Y%m%d_%H%M%S).dump"

echo "migrate-postgres: stopping the services using the database..."
docker compose ps --services --status running | grep -vx db | xargs -r docker compose stop

echo "migrate-postgres: dumping $DB_NAME from the running (old) db container to $DUMP_FILE..."
docker compose exec -T db pg_dump -U "$DB_USER" -Fc "$DB_NAME" > "$DUMP_FILE"
if [ ! -s "$DUMP_FILE" ]; then
    echo "migrate-postgres: dump is empty, aborting." >&2
    exit 1
fi

cleanup_on_error() {
    echo "migrate-postgres: FAILED. Removing $NEW_VOLUME so the next run retries." >&2
    echo "migrate-postgres: $OLD_VOLUME is untouched; revert the compose change to roll back." >&2
    docker compose rm -sf db || true
    docker volume rm "$NEW_VOLUME" || true
}
trap cleanup_on_error ERR

docker compose rm -sf db
echo "migrate-postgres: starting the new db on $NEW_VOLUME..."
docker compose up -d --wait db

echo "migrate-postgres: restoring..."
docker compose exec -T db pg_restore -U "$DB_USER" -d "$DB_NAME" --single-transaction --exit-on-error --no-owner < "$DUMP_FILE"

trap - ERR
echo "migrate-postgres: done. Once verified, drop the old data with: docker volume rm $OLD_VOLUME"
