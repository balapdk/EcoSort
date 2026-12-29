#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================
# EcoSort Azure Deployment Script
# ==========================================

STORAGE_ACCOUNT="ecosortstorage05"
CONTAINER="releases"
CLIENT_ID="ce716cab-7a85-4df7-8218-f87cc23eaa7d"

RELEASE_NAME="${1:-}"
EXPECTED_COMMIT="${2:-}"

BASE_DIR="/opt/ecosort"
RELEASES_DIR="$BASE_DIR/releases"
CURRENT_LINK="$BASE_DIR/current"
WEB_ROOT="/var/www/ecosort"
LOG_FILE="$BASE_DIR/deployment.log"

WORK_DIR=""
PREVIOUS_TARGET=""
SWITCHED=0
DEPLOYMENT_SUCCESS=0

# ==========================================
# Functions
# ==========================================

log() {
    printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"
}

fail() {
    log "ERROR: $*"
    exit 1
}

cleanup() {
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf -- "$WORK_DIR"
    fi
}

rollback() {
    log "Deployment failed. Starting rollback."

    if [[ -z "$PREVIOUS_TARGET" || ! -d "$PREVIOUS_TARGET" ]]; then
        log "ERROR: Previous release is unavailable."
        return 1
    fi

    local temporary_link

    temporary_link="$BASE_DIR/.current-rollback-$$"

    rm -f -- "$temporary_link"

    ln -s "$PREVIOUS_TARGET" "$temporary_link"

    mv -Tf "$temporary_link" "$CURRENT_LINK"

    log "Previous release restored: $PREVIOUS_TARGET"

    if verify_health; then
        log "ROLLBACK_COMPLETED"
        return 0
    fi

    log "ERROR: Rollback health verification failed."
    return 1
}

on_exit() {
    local exit_code=$?

    trap - EXIT

    if [[ "$DEPLOYMENT_SUCCESS" -ne 1 && "$SWITCHED" -eq 1 ]]; then
        rollback || true
    fi

    cleanup

    exit "$exit_code"
}

verify_health() {
    local response

    response="$(curl \
        --fail \
        --silent \
        --show-error \
        --max-time 10 \
        http://127.0.0.1/health.json)" || return 1

    python3 - "$response" <<'PY'
import json
import sys

try:
    data = json.loads(sys.argv[1])
except (ValueError, IndexError):
    raise SystemExit(1)

if data.get("status") != "ok":
    raise SystemExit(1)
PY
}

verify_deployed_release() {
    local expected="$1"
    local response

    # Verify homepage
    curl \
        --fail \
        --silent \
        --show-error \
        --max-time 10 \
        http://127.0.0.1/ \
        -o /dev/null || return 1

    # Verify required assets
    for asset in \
        index.html \
        styles.css \
        logic.js \
        app.js \
        health.json \
        version.json
    do
        curl \
            --fail \
            --silent \
            --show-error \
            --max-time 10 \
            "http://127.0.0.1/$asset" \
            -o /dev/null || return 1
    done

    verify_health || return 1

    response="$(curl \
        --fail \
        --silent \
        --show-error \
        --max-time 10 \
        http://127.0.0.1/version.json)" || return 1

    python3 - "$response" "$expected" <<'PY'
import json
import sys

try:
    data = json.loads(sys.argv[1])
except (ValueError, IndexError):
    raise SystemExit(1)

if data.get("commit") != sys.argv[2]:
    raise SystemExit(1)

if not data.get("version"):
    raise SystemExit(1)
PY
}

# ==========================================
# Validate execution environment
# ==========================================

if [[ "$(id -u)" -ne 0 ]]; then
    fail "Run this script with sudo or as root."
fi

if [[ -z "$RELEASE_NAME" || -z "$EXPECTED_COMMIT" ]]; then
    fail "Usage: deploy.sh RELEASE_NAME EXPECTED_COMMIT"
fi

if [[ ! "$RELEASE_NAME" =~ ^[a-zA-Z0-9._-]+\.zip$ ]]; then
    fail "Invalid release filename."
fi

if [[ ! "$EXPECTED_COMMIT" =~ ^[a-fA-F0-9]{40}$ ]]; then
    fail "Expected commit must be a 40-character Git SHA."
fi

for command in \
    az \
    curl \
    unzip \
    sha256sum \
    python3 \
    flock \
    readlink
do
    command -v "$command" >/dev/null 2>&1 ||
        fail "Required command not found: $command"
done

RELEASE_ID="${RELEASE_NAME%.zip}"
RELEASE_DIR="$RELEASES_DIR/$RELEASE_ID"

# ==========================================
# Validate existing release structure
# ==========================================

mkdir -p "$RELEASES_DIR"

if [[ ! -L "$CURRENT_LINK" ]]; then
    fail "Current release link does not exist."
fi

PREVIOUS_TARGET="$(readlink -f "$CURRENT_LINK")"

if [[ ! -d "$PREVIOUS_TARGET" ]]; then
    fail "Previous release directory does not exist."
fi

if [[ ! -L "$WEB_ROOT" ]]; then
    fail "Web root must be a symbolic link."
fi

if [[ "$(readlink "$WEB_ROOT")" != "$CURRENT_LINK" ]]; then
    fail "Web root points to an unexpected location."
fi

# ==========================================
# Prevent concurrent deployments
# ==========================================

exec 9>"$BASE_DIR/deploy.lock"

flock -n 9 || fail "Another deployment is running."

WORK_DIR="$(mktemp -d)"

trap on_exit EXIT

log "DEPLOYMENT_STARTED"
log "Release: $RELEASE_ID"
log "Expected commit: $EXPECTED_COMMIT"
log "Previous release: $PREVIOUS_TARGET"

# ==========================================
# Authenticate using VM managed identity
# ==========================================

log "Authenticating using VM managed identity."

az login \
    --identity \
    --client-id "$CLIENT_ID" \
    --allow-no-subscriptions \
    --output none

# ==========================================
# Download release ZIP
# ==========================================

log "Downloading release ZIP."

az storage blob download \
    --account-name "$STORAGE_ACCOUNT" \
    --container-name "$CONTAINER" \
    --name "$RELEASE_NAME" \
    --file "$WORK_DIR/$RELEASE_NAME" \
    --auth-mode login \
    --output none

# ==========================================
# Download checksum
# ==========================================

log "Downloading SHA-256 checksum."

az storage blob download \
    --account-name "$STORAGE_ACCOUNT" \
    --container-name "$CONTAINER" \
    --name "$RELEASE_NAME.sha256" \
    --file "$WORK_DIR/$RELEASE_NAME.sha256" \
    --auth-mode login \
    --output none

# ==========================================
# Verify release integrity
# ==========================================

cd "$WORK_DIR"

log "Verifying SHA-256 checksum."

sha256sum -c "$RELEASE_NAME.sha256" ||
    fail "SHA-256 checksum verification failed."

log "Checking ZIP integrity."

unzip -t "$RELEASE_NAME" >/dev/null ||
    fail "ZIP integrity verification failed."

# ==========================================
# Extract into staging directory
# ==========================================

STAGING_DIR="$(mktemp -d "$RELEASES_DIR/.staging-XXXXXXXX")"

log "Extracting release into staging directory."

unzip -oq "$RELEASE_NAME" -d "$STAGING_DIR"

# ==========================================
# Validate required files
# ==========================================

for file in \
    index.html \
    styles.css \
    logic.js \
    app.js \
    health.json \
    version.json
do
    if [[ ! -f "$STAGING_DIR/$file" ]]; then
        fail "Missing required file: $file"
    fi
done

# ==========================================
# Validate release metadata
# ==========================================

python3 - "$STAGING_DIR/version.json" "$EXPECTED_COMMIT" <<'PY'
import json
import sys

path = sys.argv[1]
expected_commit = sys.argv[2]

with open(path, encoding="utf-8") as file:
    data = json.load(file)

if data.get("commit") != expected_commit:
    raise SystemExit("ERROR: Release commit mismatch")

if not data.get("version"):
    raise SystemExit("ERROR: Release version missing")

print("Release metadata verified")
PY

# ==========================================
# Prepare release permissions
# ==========================================

chown -R root:root "$STAGING_DIR"

find "$STAGING_DIR" -type d -exec chmod 755 {} \;
find "$STAGING_DIR" -type f -exec chmod 644 {} \;

# ==========================================
# Publish version-specific directory
# ==========================================

if [[ -e "$RELEASE_DIR" || -L "$RELEASE_DIR" ]]; then
    fail "Release directory already exists: $RELEASE_DIR"
fi

mv "$STAGING_DIR" "$RELEASE_DIR"

log "Release prepared: $RELEASE_DIR"

# ==========================================
# Switch to new release
# ==========================================

TEMP_LINK="$BASE_DIR/.current-new-$$"

rm -f -- "$TEMP_LINK"

ln -s "$RELEASE_DIR" "$TEMP_LINK"

# Atomic replacement of current release link
mv -Tf "$TEMP_LINK" "$CURRENT_LINK"

SWITCHED=1

log "Switched current release to: $RELEASE_DIR"

# ==========================================
# Verify deployed application
# ==========================================

log "Verifying deployed application."

if ! verify_deployed_release "$EXPECTED_COMMIT"; then
    fail "Post-deployment verification failed."
fi

# ==========================================
# Record successful deployment
# ==========================================

{
    echo "========================================"
    echo "Release: $RELEASE_ID"
    echo "Commit: $EXPECTED_COMMIT"
    echo "Previous: $PREVIOUS_TARGET"
    echo "Current: $RELEASE_DIR"
    echo "Status: SUCCESS"
    echo "UTC: $(date -u +%FT%TZ)"
} >> "$LOG_FILE"

DEPLOYMENT_SUCCESS=1

log "DEPLOYMENT_SUCCESS"
log "Release: $RELEASE_ID"
log "Commit: $EXPECTED_COMMIT"
log "Previous: $PREVIOUS_TARGET"
log "Current: $RELEASE_DIR"