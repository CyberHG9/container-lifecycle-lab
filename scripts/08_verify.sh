#!/usr/bin/env bash
# Advanced A4: automated PASS/FAIL checks (T10). Read-only for persistent data.
# Optional: EXPECTED_VERSION=6.14.1 ./scripts/08_verify.sh
source "$(dirname "$0")/lib.sh"

PASSED=0
FAILED=0
# expect "<name>" "<expected>" "<actual>"
expect() {
  if [ "$2" = "$3" ]; then
    PASSED=$((PASSED + 1)); printf 'PASS  %-48s (%s)\n' "$1" "$3"
  else
    FAILED=$((FAILED + 1)); printf 'FAIL  %-48s expected [%s] got [%s]\n' "$1" "$2" "${3:-nothing}"
  fi
}
http_code() { curl -sS -m 10 -o /dev/null -w '%{http_code}' "$@" 2>/dev/null || true; }
record_state() {
  local tmp result="different"
  tmp="$(mktemp)"
  if curl -fsS -m 10 "$BASE_URL/store/$(cat "$EVIDENCE/record.hash" 2>/dev/null)" -o "$tmp" 2>/dev/null &&
     cmp -s "$EVIDENCE/record.txt" "$tmp"; then result="identical"; fi
  rm -f "$tmp"
  echo "$result"
}

main() {
  require_owner_id
  local expected id version image volume binding valkey_ports cache_value record
  expected="${EXPECTED_VERSION:-$(env_get PODINFO_VERSION)}"
  id="$(container_id || true)"
  version="$(running_version "$BASE_URL" 2>/dev/null || true)"
  image="$(docker inspect --format '{{.Config.Image}}' "$id" 2>/dev/null || true)"
  volume="$(data_mount "$id" 2>/dev/null || true)"
  binding="$(docker inspect --format '{{range $p, $b := .HostConfig.PortBindings}}{{range $b}}{{.HostIp}}{{end}}{{end}}' "$id" 2>/dev/null || true)"
  valkey_ports="$(docker port "$(dc ps -q valkey)" 2>/dev/null || true)"
  record="$(record_state)"

  title "Health"
  expect "GET /readyz returns 200" "200" "$(http_code "$BASE_URL/readyz")"
  expect "Podinfo container is running" "running" "$(docker inspect --format '{{.State.Status}}' "$id" 2>/dev/null || true)"

  title "Data"
  expect "Original record read back" "identical" "$record"
  expect "Persistent volume mounted at /data" "$DATA_VOLUME" "$volume"

  title "Version and post-upgrade persistence"
  expect "Running version" "$expected" "$version"
  expect "Running image" "stefanprodan/podinfo:$expected" "$image"
  expect "Upgraded to $TARGET_VERSION AND original data intact" "$TARGET_VERSION identical" "$version $record"

  title "Network isolation"
  expect "Podinfo published on loopback only" "127.0.0.1" "$binding"
  expect "Valkey has no published port" "none" "${valkey_ports:-none}"

  title "Cache"
  curl -sS -m 10 -o /dev/null --data-binary "verify-$OWNER_ID" "$BASE_URL/cache/mst-verify" 2>/dev/null || true
  cache_value="$(curl -fsS -m 10 "$BASE_URL/cache/mst-verify" 2>/dev/null || true)"
  expect "Cache write/read round trip" "verify-$OWNER_ID" "$cache_value"

  title "Summary"
  echo "Passed: $PASSED  Failed: $FAILED"
  [ "$FAILED" -eq 0 ] || fail "$FAILED check(s) failed"
  pass "All checks passed"
}
record_evidence "${EVIDENCE_NAME:-08_verify_T10}"
