#!/usr/bin/env bash
# Step 1: deploy and check access (T01, T02)
source "$(dirname "$0")/lib.sh"

main() {
  require_owner_id
  title "Deploy"
  run dc up -d
  wait_ready "$BASE_URL"
  sleep 6   # give the container healthchecks time to report
  run dc ps -a

  title "T01 - application is available"
  run curl -sS -i "$BASE_URL/readyz"
  run curl -sS "$BASE_URL/version"
  echo
  [ "$(running_version "$BASE_URL")" = "$(env_get PODINFO_VERSION)" ] || fail "Unexpected version"
  pass "T01: Podinfo $(env_get PODINFO_VERSION) is ready"

  title "T02 - independent clients can reach the service"
  echo "Client 1: this computer, through the published port (used above)."
  echo "Client 2: a temporary container on the Docker network, using the service name."
  run docker run --rm --network "$NETWORK" "$(running_image)" curl -sS -i http://podinfo:9898/readyz
  pass "T02: second client context reached podinfo:9898"

  title "Network, ports and storage identity"
  run docker network inspect "$NETWORK" --format '{{.Name}} driver={{.Driver}}{{range .Containers}} | {{.Name}} {{.IPv4Address}}{{end}}'
  run docker ps --filter label=com.docker.compose.project=mst --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
  run docker volume inspect "$DATA_VOLUME"
  echo "Podinfo container ID: $(container_id)"
  echo "Volume mounted at /data: $(data_mount "$(container_id)")"
}
record_evidence 01_deploy_T01_T02
