#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================
# EcoSort Rollback Script
# ==========================================

BASE_DIR="/opt/ecosort"
RELEASES_DIR="$BASE_DIR/releases"
CURRENT_LINK="$BASE_DIR/current"
WEB_ROOT="/var/www/ecosort"
LOG_FILE="$BASE_DIR/deployment.log"

TARGET_RELEASE="${1:-}"

if [[ -z "$TARGET_RELEASE" ]]; then
    echo "Usage: rollback.sh RELEASE_DIRECTORY_NAME"
    exit 1
fi

if [[ ! "$TARGET_RELEASE" =~ ^[a-zA-Z0-9._-]+$ ]]; then
    echo "ERROR: Invalid release name"
    exit 1
fi

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERROR: Run rollback.sh using sudo"
    exit 1
fi

TARGET_DIR="$RELEASES_DIR/$TARGET_RELEASE"

if [[ ! -d "$TARGET_DIR" ]]; then
    echo "ERROR: Target release does not exist: $TARGET_DIR"
    exit 1
fi

if [[ ! -L "$CURRENT_LINK" ]]; then
    echo "ERROR: Current release link is missing"
    exit 1
fi

if [[ ! -L "$WEB_ROOT" ]]; then
    echo "ERROR: Web root link is missing"
    exit 1
fi

if [[ "$(readlink "$WEB_ROOT")" != "$CURRENT_LINK" ]]; then
    echo "ERROR: Unexpected web root target"
    exit 1
fi

# Prevent concurrent release operations
exec 9>"$BASE_DIR/deploy.lock"

flock -n 9 || {
    echo "ERROR: Another release operation is running"
    exit 1
}

PREVIOUS_DIR="$(readlink -f "$CURRENT_LINK")"

if [[ "$PREVIOUS_DIR" == "$TARGET_DIR" ]]; then
    echo "Target release is already active"
    exit 0
fi

# Switch release atomically
TEMP_LINK="$BASE_DIR/.current-rollback-$$"

trap 'rm -f "$TEMP_LINK"' EXIT

ln -s "$TARGET_DIR" "$TEMP_LINK"

mv -Tf "$TEMP_LINK" "$CURRENT_LINK"

# Verify application health
if ! curl -fsS http://127.0.0.1/health.json |
    python3 -c '
import json
import sys
data = json.load(sys.stdin)
sys.exit(0 if data.get("status") == "ok" else 1)
'; then

    echo "ERROR: Rollback target failed health verification"

    RESTORE_LINK="$BASE_DIR/.current-restore-$$"

    ln -s "$PREVIOUS_DIR" "$RESTORE_LINK"
    mv -Tf "$RESTORE_LINK" "$CURRENT_LINK"

    echo "Original release restored"
    exit 1
fi

{
    echo "========================================"
    echo "Action: ROLLBACK"
    echo "Previous: $PREVIOUS_DIR"
    echo "Current: $TARGET_DIR"
    echo "Status: SUCCESS"
    echo "UTC: $(date -u +%FT%TZ)"
} >> "$LOG_FILE"

echo "ROLLBACK_SUCCESS"
echo "Previous: $PREVIOUS_DIR"
echo "Current: $TARGET_DIR"
