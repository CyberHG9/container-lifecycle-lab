#!/usr/bin/env bash
# Advanced A1: Podinfo + separate Valkey cache (T07)
source "$(dirname "$0")/lib.sh"

main() {
  require_owner_id
  wait_ready "$BASE_URL"
  local key="mst-$OWNER_ID" status

  title "Topology"
  run dc ps
  run dc exec -T valkey valkey-cli ping
  run dc exec -T valkey valkey-server --version
  run docker inspect --format '{{json .Config.Cmd}}' "$(container_id)"
  run docker network inspect "$NETWORK" --format '{{range .Containers}}{{.Name}} {{.IPv4Address}} | {{end}}'
  echo "Published ports of valkey (empty = not published):"
  run docker port "$(dc ps -q valkey)"

  title "Cache write: POST /cache/$key"
  printf 'MST-ID=%s\ncache-test line two\n' "$OWNER_ID" > "$EVIDENCE/cache_expected.txt"
  run cat "$EVIDENCE/cache_expected.txt"
  status="$(curl -sS -m 10 -o /dev/null -w '%{http_code}' --data-binary @"$EVIDENCE/cache_expected.txt" "$BASE_URL/cache/$key")"
  echo "POST /cache/$key -> HTTP $status"
  [ "$status" = "202" ] || fail "Expected HTTP 202"

  title "Cache read: GET /cache/$key"
  status="$(curl -sS -m 10 -o "$EVIDENCE/cache_readback.txt" -w '%{http_code}' "$BASE_URL/cache/$key")"
  echo "GET /cache/$key -> HTTP $status"
  [ "$status" = "200" ] || fail "Expected HTTP 200"
  run cat "$EVIDENCE/cache_readback.txt"
  run cmp "$EVIDENCE/cache_expected.txt" "$EVIDENCE/cache_readback.txt"

  title "Proof that the value is stored inside Valkey"
  run dc exec -T valkey valkey-cli GET "$key"
  pass "T07: cache write and read match byte for byte"
}
record_evidence 05_cache_T07
