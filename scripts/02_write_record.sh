#!/usr/bin/env bash
# Step 2: create ONE unique record and read it back (T03)
source "$(dirname "$0")/lib.sh"

main() {
  require_owner_id
  wait_ready "$BASE_URL"
  [ ! -f "$EVIDENCE/record.txt" ] ||
    fail "The record already exists. It must NOT be recreated: that would not prove persistence."

  title "Create the expected content BEFORE sending it"
  printf 'MST-ID=%s\npersistence-proof created=%s nonce=%s-%s\n' \
    "$OWNER_ID" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$RANDOM" "$RANDOM" > "$EVIDENCE/record.txt"
  run cat "$EVIDENCE/record.txt"

  title "Write it: POST /store"
  printf '\n$ curl -sS --data-binary @evidence/record.txt %s/store\n' "$BASE_URL"
  local response hash
  if ! response="$(curl -fsS -m 10 --data-binary @"$EVIDENCE/record.txt" "$BASE_URL/store")"; then
    rm -f "$EVIDENCE/record.txt"
    fail "Write failed (check: docker compose logs podinfo)"
  fi
  echo "$response"
  hash="$(echo "$response" | grep -oE '[a-f0-9]{40}' | head -n 1)"
  [ -n "$hash" ] || fail "No hash in the response"
  echo "$hash" > "$EVIDENCE/record.hash"
  echo "Saved hash: $hash"

  title "Read it back: GET /store/{hash}"
  compare_record T03

  title "Where the data lives"
  echo "Volume: $(data_mount "$(container_id)") mounted at /data"
  run dc exec -T podinfo ls -ln /data
}
record_evidence 02_write_record_T03
