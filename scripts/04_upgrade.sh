#!/usr/bin/env bash
# Step 4: upgrade the pinned image and verify the original data (T05, T06)
source "$(dirname "$0")/lib.sh"

main() {
  wait_ready "$BASE_URL"

  title "BEFORE upgrade"
  local old_id new_id
  old_id="$(container_id)"
  [ "$(running_version "$BASE_URL")" = "$START_VERSION" ] ||
    fail "Running version is not $START_VERSION (already upgraded?)"
  echo "Container ID: $old_id"
  run curl -sS "$BASE_URL/version"
  echo
  run docker inspect --format 'image={{.Config.Image}} imageID={{.Image}}' "$old_id"
  compare_record T06_before

  title "Change the version in the deployment source (one line)"
  cp "$ENV_FILE" "$EVIDENCE/env_before_upgrade.txt"
  sed -i.bak "s/^PODINFO_VERSION=.*/PODINFO_VERSION=$TARGET_VERSION/" "$ENV_FILE"
  rm -f "$ENV_FILE.bak"
  cp "$ENV_FILE" "$EVIDENCE/env_after_upgrade.txt"
  run diff "$EVIDENCE/env_before_upgrade.txt" "$EVIDENCE/env_after_upgrade.txt" || true

  title "Apply the change"
  run dc up -d
  wait_ready "$BASE_URL"

  title "T05 - AFTER upgrade"
  new_id="$(container_id)"
  echo "Container ID: $new_id"
  run curl -sS "$BASE_URL/version"
  echo
  run docker inspect --format 'image={{.Config.Image}} imageID={{.Image}}' "$new_id"
  run docker image inspect "stefanprodan/podinfo:$TARGET_VERSION" --format 'digests={{.RepoDigests}}'
  [ "$old_id" != "$new_id" ] || fail "Container was not replaced"
  [ "$(running_version "$BASE_URL")" = "$TARGET_VERSION" ] || fail "Version is not $TARGET_VERSION"
  [ "$(running_image)" = "stefanprodan/podinfo:$TARGET_VERSION" ] || fail "Wrong image"
  pass "T05: running version and image are $TARGET_VERSION"

  title "T06 - original data after the upgrade"
  echo "Volume: $(data_mount "$new_id")"
  [ "$(data_mount "$new_id")" = "$DATA_VOLUME" ] || fail "Volume changed"
  compare_record T06_after
  pass "T06: original data survived the upgrade"
}
record_evidence 04_upgrade_T05_T06
