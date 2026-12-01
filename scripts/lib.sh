#!/usr/bin/env bash
# Shared functions. Every script loads this file; do not run it directly.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT/deployment/.env"
# Paths are relative to the project folder (we cd into it below)
EVIDENCE="evidence"
BACKUPS="backups"
cd "$ROOT"
mkdir -p "$EVIDENCE"

if [ ! -f "$ENV_FILE" ]; then
  echo "Missing deployment/.env - create it first:"
  echo "  cp deployment/.env.example deployment/.env"
  exit 1
fi

# Variables already set in your shell would override .env, so clear them.
unset OWNER_ID PODINFO_VERSION VALKEY_VERSION HOST_PORT RESTORE_PORT

# Read one value from .env
env_get() { grep -E "^$1=" "$ENV_FILE" | tail -n 1 | cut -d= -f2-; }

OWNER_ID="$(env_get OWNER_ID)"
BASE_URL="http://127.0.0.1:$(env_get HOST_PORT)"
RESTORE_URL="http://127.0.0.1:$(env_get RESTORE_PORT)"
DATA_VOLUME="mst-podinfo-data"
NETWORK="mst-net"
START_VERSION="6.14.1"
TARGET_VERSION="6.17.0"

dc()         { docker compose -f "$ROOT/deployment/compose.yaml" "$@"; }
dc_restore() { docker compose --env-file "$ENV_FILE" -f "$ROOT/deployment/compose.restore.yaml" "$@"; }

title() { printf '\n=== %s ===\n' "$*"; }
# Print the exact command, then execute it (so the evidence shows both)
run()   { printf '\n$ %s\n' "$*"; "$@"; }
pass()  { printf 'PASS: %s\n' "$*"; }
fail()  { printf 'FAIL: %s\n' "$*"; exit 1; }

require_owner_id() {
  case "$OWNER_ID" in
    ""|CHANGE_ME|*[!A-Za-z0-9_-]*) fail "Set OWNER_ID in deployment/.env first" ;;
  esac
}

# Run the function main() and save everything it prints in evidence/<name>.txt
# An older file with the same name is moved to evidence/old/ (never overwritten).
record_evidence() {
  local file="$EVIDENCE/$1.txt"
  if [ -f "$file" ]; then
    mkdir -p "$EVIDENCE/old"
    mv "$file" "$EVIDENCE/old/$1.$(date +%Y%m%d-%H%M%S).txt"
  fi
  { echo "# $1"; echo "# Date: $(date '+%Y-%m-%d %H:%M:%S %Z')"; main; } 2>&1 | tee "$file"
}

wait_ready() {
  local url="$1" i
  for i in $(seq 1 60); do
    if curl -fsS -m 3 "$url/readyz" >/dev/null 2>&1; then return 0; fi
    sleep 1
  done
  fail "$url/readyz did not answer within 60 seconds (check: docker compose logs)"
}

container_id()    { dc ps -a -q podinfo; }
running_version() { curl -fsS -m 5 "$1/version" | sed -n 's/.*"version": *"\([^"]*\)".*/\1/p'; }
running_image()   { docker inspect --format '{{.Config.Image}}' "$(container_id)"; }
data_mount()      { docker inspect --format '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Name}}{{end}}{{end}}' "$1"; }

# Download the original record and compare it byte by byte with the saved copy
compare_record() {
  local label="$1" url="${2:-$BASE_URL}" hash out
  [ -f "$EVIDENCE/record.txt" ] || fail "No record yet: run scripts/02_write_record.sh"
  hash="$(cat "$EVIDENCE/record.hash")"
  out="$EVIDENCE/readback_$label.txt"
  printf '\n$ curl -fsS %s/store/%s -o evidence/readback_%s.txt\n' "$url" "$hash" "$label"
  curl -fsS -m 10 "$url/store/$hash" -o "$out" || fail "Could not read the record"
  echo "--- content read back ---"
  cat "$out"
  echo "-------------------------"
  ( cd "$EVIDENCE" && run shasum -a 256 record.txt "readback_$label.txt" )
  run cmp "$EVIDENCE/record.txt" "$out" && pass "$label: record is identical, byte for byte"
}
