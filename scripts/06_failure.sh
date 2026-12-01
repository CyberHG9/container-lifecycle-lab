#!/usr/bin/env bash
# Advanced A2: stop Valkey on purpose, observe, recover (T08)
source "$(dirname "$0")/lib.sh"

KEY=""
http_get_cache()  { curl -sS -m 20 -o "$EVIDENCE/cache_failure_response.txt" -w '%{http_code}' "$BASE_URL/cache/$KEY" || true; }
http_post_cache() { curl -sS -m 20 -o "$EVIDENCE/cache_failure_response.txt" -w '%{http_code}' --data-binary @"$EVIDENCE/cache_expected.txt" "$BASE_URL/cache/$KEY" || true; }
show_response()   { echo "body:"; cat "$EVIDENCE/cache_failure_response.txt" 2>/dev/null || true; echo; }

# If anything goes wrong, never leave Valkey stopped
trap 'dc start valkey >/dev/null 2>&1 || true' EXIT

main() {
  require_owner_id
  wait_ready "$BASE_URL"
  KEY="mst-$OWNER_ID"
  [ -f "$EVIDENCE/cache_expected.txt" ] || fail "Run scripts/05_cache.sh first"

  title "Baseline (Valkey running)"
  echo "POST -> HTTP $(http_post_cache)"
  echo "GET  -> HTTP $(http_get_cache)"
  show_response

  title "FAILURE: stop Valkey"
  run dc stop valkey
  run dc ps -a
  sleep 3

  title "Observed behaviour during the outage"
  local post_status get_status ready_status
  post_status="$(http_post_cache)"
  echo "POST /cache/$KEY -> HTTP $post_status"; show_response
  get_status="$(http_get_cache)"
  echo "GET  /cache/$KEY -> HTTP $get_status"; show_response
  ready_status="$(curl -sS -m 5 -o /dev/null -w '%{http_code}' "$BASE_URL/readyz")"
  echo "GET  /readyz -> HTTP $ready_status"
  [ "$post_status" != "202" ] || fail "Cache write should fail while Valkey is stopped"
  [ "$get_status" != "200" ] || fail "Cache read should fail while Valkey is stopped"
  echo "Persistent file storage does not depend on the cache:"
  compare_record T08_during_outage
  run dc logs --no-color --tail 12 podinfo

  title "RECOVERY: start Valkey"
  run dc start valkey
  local i status=""
  for i in $(seq 1 30); do
    dc exec -T valkey valkey-cli ping >/dev/null 2>&1 && break
    sleep 1
  done
  echo "Old key, read BEFORE writing again (the cache lives in memory only):"
  echo "GET  /cache/$KEY -> HTTP $(http_get_cache)"
  echo "Write it again:"
  for i in $(seq 1 30); do
    status="$(http_post_cache 2>/dev/null)"
    [ "$status" = "202" ] && break
    sleep 1
  done
  echo "POST /cache/$KEY -> HTTP $status"
  [ "$status" = "202" ] || fail "Cache did not recover"
  status="$(http_get_cache)"
  echo "GET  /cache/$KEY -> HTTP $status"
  [ "$status" = "200" ] || fail "Cache read failed after recovery"
  show_response
  run cmp "$EVIDENCE/cache_expected.txt" "$EVIDENCE/cache_failure_response.txt"
  run dc ps
  pass "T08: outage observed and cache recovered"
}
record_evidence 06_failure_T08
