#!/usr/bin/env bash
# Step 0: record the execution environment
source "$(dirname "$0")/lib.sh"

main() {
  title "Operating system and hardware"
  if command -v sw_vers >/dev/null 2>&1; then
    run sw_vers
    run sysctl -n machdep.cpu.brand_string
    run sysctl -n hw.ncpu
    run sysctl -n hw.memsize
  else
    run uname -srm
  fi

  title "Tool versions"
  run docker version --format 'Docker client {{.Client.Version}} / server {{.Server.Version}}'
  run docker compose version
  run curl --version
  run bash --version

  title "Resources given to Docker"
  run docker info --format 'CPUs={{.NCPU}} MemoryBytes={{.MemTotal}} Arch={{.Architecture}}'

  title "Configuration check"
  run dc config --quiet
  pass "Docker is running and compose.yaml is valid"
}
record_evidence 00_environment
