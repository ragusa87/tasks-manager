#!/bin/bash
set -e

# Parse command line arguments
SKIP_BACKUP=false
FORCE=false
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-backup)
            SKIP_BACKUP=true
            shift
            ;;
        --force)
            FORCE=true
            shift
            ;;
        *)
            echo "Unknown option: $1" >&2
            echo "Usage: $0 [--no-backup] [--force]" >&2
            exit 1
            ;;
    esac
done

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
cd "$SCRIPT_DIR/.."

# Pull, then re-exec the freshly pulled script: bash keeps running the old file
# otherwise, so changes to this script would only apply on the next deploy.
if [ -z "${UPGRADE_SH_REEXECUTED:-}" ]; then
    OLD_HEAD=$(git rev-parse HEAD)
    git fetch
    git reset --hard origin/main
    if [ "$OLD_HEAD" != "$(git rev-parse HEAD)" ]; then
        FORCE=true
    fi
    ARGS=()
    [ "$SKIP_BACKUP" = true ] && ARGS+=(--no-backup)
    [ "$FORCE" = true ] && ARGS+=(--force)
    export UPGRADE_SH_REEXECUTED=1
    exec "$SCRIPT_DIR/upgrade.sh" "${ARGS[@]}"
fi

if [ "$FORCE" = true ]; then
    if [ "$SKIP_BACKUP" = false ]; then
        ./bin/backup.sh
    fi
    echo "Running docker compose up..."
    docker compose pull
    ./bin/migrate-postgres.sh
    docker compose up -d --build --remove-orphans
else
    echo "Already up to date, nothing to do (use --force to redeploy)."
fi
