#!/usr/bin/env bash
# Advanced A3: backup outside the volume, restore into a NEW empty volume (T09)
source "$(dirname "$0")/lib.sh"

RESTORE_VOLUME="mst-restore-data"

# If anything goes wrong, never leave the main application stopped
trap 'dc start podinfo >/dev/null 2>&1 || true' EXIT

main() {
  wait_ready "$BASE_URL"
  if docker volume inspect "$RESTORE_VOLUME" >/dev/null 2>&1; then
    fail "$RESTORE_VOLUME already exists. The test needs an EMPTY volume. To repeat it:
  docker compose --env-file deployment/.env -f deployment/compose.restore.yaml down
  docker volume rm $RESTORE_VOLUME"
  fi
  mkdir -p "$BACKUPS"
  local image backup
  image="$(running_image)"
  backup="$BACKUPS/podinfo-data-$(date +%Y%m%d-%H%M%S).tar"
  compare_record T09_original

  title "1. Stop writes, then back up the volume"
  run dc stop podinfo
  printf '\n$ docker run --rm --network none --user 0:0 -v %s:/data:ro %s tar -C /data -cf - . > backups/%s\n' \
    "$DATA_VOLUME" "$image" "$(basename "$backup")"
  docker run --rm --network none --user 0:0 -v "$DATA_VOLUME:/data:ro" "$image" tar -C /data -cf - . > "$backup"
  run ls -l "$backup"
  run shasum -a 256 "$backup"
  run tar -tf "$backup"
  run dc start podinfo
  wait_ready "$BASE_URL"

  title "2. Create a new volume and prove it is empty"
  run docker volume create "$RESTORE_VOLUME"
  run docker run --rm --network none -v "$RESTORE_VOLUME:/data" "$image" ls -lA /data
  [ -z "$(docker run --rm --network none -v "$RESTORE_VOLUME:/data" "$image" ls -A /data)" ] ||
    fail "New volume is not empty"
  pass "Restore volume is empty"

  title "3. Restore the backup into the new volume"
  printf '\n$ docker run --rm -i --network none --user 0:0 -v %s:/data %s tar -C /data -xf - < backups/%s\n' \
    "$RESTORE_VOLUME" "$image" "$(basename "$backup")"
  docker run --rm -i --network none --user 0:0 -v "$RESTORE_VOLUME:/data" "$image" tar -C /data -xf - < "$backup"
  run docker run --rm --network none --user 0:0 -v "$RESTORE_VOLUME:/data" "$image" chown -R 100:101 /data
  run docker run --rm --network none -v "$RESTORE_VOLUME:/data" "$image" ls -ln /data

  title "4. Attach a fresh Podinfo instance to the restored volume"
  run dc_restore up -d
  wait_ready "$RESTORE_URL"
  local restore_id
  restore_id="$(dc_restore ps -q podinfo-restore)"
  echo "Restore container ID: $restore_id"
  echo "Original container ID: $(container_id)"
  echo "Restore volume: $(data_mount "$restore_id")"
  [ "$(data_mount "$restore_id")" = "$RESTORE_VOLUME" ] || fail "Wrong volume attached"

  title "5. Read the original record from the restored instance"
  compare_record T09_restored "$RESTORE_URL"
  run docker volume ls --filter name=mst-
  pass "T09: independent backup restored and verified (original volume untouched)"
  echo "The restore instance stays running on $RESTORE_URL for your demonstration."
}
record_evidence 07_backup_restore_T09
