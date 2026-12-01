#!/usr/bin/env bash
# Step 3: remove the container, create a new one, same data (T04)
source "$(dirname "$0")/lib.sh"

main() {
  wait_ready "$BASE_URL"

  title "BEFORE replacement"
  local old_id new_id old_version old_volume
  old_id="$(container_id)"
  old_version="$(running_version "$BASE_URL")"
  old_volume="$(data_mount "$old_id")"
  echo "Container ID: $old_id"
  echo "Version:      $old_version"
  echo "Volume:       $old_volume"
  compare_record T04_before

  title "Remove the container (the volume is NOT removed)"
  run dc rm --stop --force podinfo
  run docker ps -a --filter name=mst-podinfo --format 'table {{.ID}}\t{{.Names}}\t{{.Status}}'
  run docker volume ls --filter name=mst-

  title "Create a new container"
  run dc up -d podinfo
  wait_ready "$BASE_URL"

  title "AFTER replacement"
  new_id="$(container_id)"
  echo "Container ID: $new_id"
  echo "Version:      $(running_version "$BASE_URL")"
  echo "Volume:       $(data_mount "$new_id")"
  [ "$old_id" != "$new_id" ] || fail "Container ID did not change"
  pass "Container was replaced (new ID)"
  [ "$(data_mount "$new_id")" = "$old_volume" ] || fail "Volume changed"
  pass "Same volume reused"
  [ "$(running_version "$BASE_URL")" = "$old_version" ] || fail "Version changed"
  pass "Same application version"
  compare_record T04_after
  pass "T04: data survived container replacement"
}
record_evidence 03_replace_T04
