#!/usr/bin/env bash
# Advanced A4: applying the same configuration again is safe (T10, idempotence)
source "$(dirname "$0")/lib.sh"

snapshot() {
  echo "podinfo-container=$(dc ps -q podinfo)"
  echo "valkey-container=$(dc ps -q valkey)"
  echo "volume=$(docker volume inspect "$DATA_VOLUME" --format '{{.Name}} created={{.CreatedAt}}')"
  echo "version=$(running_version "$BASE_URL")"
  echo "data-files:"
  dc exec -T podinfo sh -c 'cd /data && sha256sum *'
}

main() {
  wait_ready "$BASE_URL"
  local before after
  title "State BEFORE re-apply"
  before="$(snapshot)"; echo "$before"

  title "Apply the same configuration again"
  run dc up -d
  wait_ready "$BASE_URL"

  title "State AFTER re-apply"
  after="$(snapshot)"; echo "$after"

  title "Comparison"
  [ "$before" = "$after" ] || fail "Something changed after re-apply"
  pass "Same containers, same volume, same version, same data"
  compare_record T10_after_reapply
}
record_evidence 09_reapply_T10
