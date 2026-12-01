# Container Lifecycle, Data Persistence and Automation

A small Docker Compose lab that answers one question: **can a container be removed, upgraded and
restored without losing data?**

It deploys [Podinfo](https://github.com/stefanprodan/podinfo) with a persistent volume and a
separate [Valkey](https://valkey.io/) cache, then tests replacement, upgrade, cache failure,
backup/restore and safe re-apply with Bash scripts that print every command and its result.

**Stack:** Docker Compose · Bash · curl · Podinfo 6.14.1 → 6.17.0 · Valkey 8.1.11

## Architecture

```mermaid
flowchart LR
    host["Host computer"]
    subgraph net["Docker network: mst-net"]
        podinfo["podinfo"]
        valkey["valkey (port not published)"]
    end
    data[("mst-podinfo-data")]
    tar["backup .tar on host"]
    rdata[("mst-restore-data")]
    restore["podinfo-restore"]

    host -->|"127.0.0.1:9898"| podinfo
    podinfo -->|"valkey:6379"| valkey
    podinfo --- data
    data -.->|backup| tar
    tar -.->|restore| rdata
    rdata --- restore
    host -->|"127.0.0.1:9899"| restore
```

| Service | Role | Published on host | Storage |
|---|---|---|---|
| `volume-init` | One-shot job that sets ownership of `/data`, then exits | none | data volume |
| `podinfo` | Application | `127.0.0.1:9898` | `mst-podinfo-data` |
| `valkey` | Cache | none | not persisted |
| `podinfo-restore` | Second instance that proves the backup works | `127.0.0.1:9899` | `mst-restore-data` |

![Containers in Docker Desktop](docs/screenshots/containers.png)

## How I built it

### 1. Describe the deployment as code

Everything is defined in [`deployment/compose.yaml`](deployment/compose.yaml). Versions are pinned
in one `.env` file, with no `latest` tags.

```yaml
  podinfo:
    image: stefanprodan/podinfo:${PODINFO_VERSION:?set PODINFO_VERSION in .env}
    ports:
      - "127.0.0.1:${HOST_PORT:-9898}:9898"   # reachable only from this computer
    volumes:
      - podinfo-data:/data                    # data lives outside the container
```

Podinfo runs as a non-root user, but a new volume belongs to root. The `volume-init` service fixes
the ownership first, so the application never needs to run as root.

### 2. Write one record and keep a copy

`02_write_record.sh` saves a unique record locally, sends it with `POST /store`, reads it back and
compares both files byte for byte (`cmp` and SHA-256). Every later test reads this same record. It
is never written again, otherwise it would not prove persistence.

### 3. Replace the container

`03_replace.sh` removes the Podinfo container and creates a new one. The script checks that the
container ID changed, while the volume, version and record stayed the same.

### 4. Upgrade the version

`04_upgrade.sh` changes one line and applies the deployment again:

```diff
-PODINFO_VERSION=6.14.1
+PODINFO_VERSION=6.17.0
```

Compose recreated Podinfo, reused the volume, and the record survived. With a single replica there
is a short interruption.

![Upgrade evidence: version change and identical record](docs/screenshots/upgrade.png)

### 5. Add a separate cache

Podinfo connects to Valkey by service name (`--cache-server=tcp://valkey:6379`). Valkey is started
with `--save "" --appendonly no`, because it is only a cache.

### 6. Break the cache on purpose

`06_failure.sh` stops Valkey, observes the behaviour and starts it again.

| Request | During the outage | After recovery |
|---|---|---|
| `POST /cache/{key}` | HTTP 200 with `"code":500` in the body | HTTP 202 |
| `GET /cache/{key}` | HTTP 404 | old key gone; works again after a new write |
| `GET /readyz` | HTTP 200 | HTTP 200 |
| `GET /store/{hash}` | record identical | record identical |

![Cache failure and recovery output (identifier masked)](docs/screenshots/cache-failure.png)

What I learned:

- Checking only for HTTP 200 would miss the failed write. Success means HTTP 202.
- A 404 does not tell a missing key apart from an unreachable cache.
- The readiness check does not cover the cache, so the cache needs its own monitoring.

### 7. Back up and restore

`07_backup_restore.sh` stops writes, archives the volume to the host, restores it into a **new,
empty** volume and attaches a second Podinfo instance. The original volume is mounted read-only
during the backup.

```bash
docker run --rm --network none --user 0:0 -v mst-podinfo-data:/data:ro \
  stefanprodan/podinfo:6.17.0 tar -C /data -cf - . > backup.tar

docker volume create mst-restore-data

docker run --rm -i --network none --user 0:0 -v mst-restore-data:/data \
  stefanprodan/podinfo:6.17.0 tar -C /data -xf - < backup.tar
```

The restore covers the file data only. The cache is not part of the backup.

![Original and restored volumes](docs/screenshots/volumes.png)

### 8. Automate the verification

`08_verify.sh` runs ten checks (health, data, version, network isolation, cache), prints PASS/FAIL
and exits with an error if any check fails. `09_reapply.sh` shows that applying the same
configuration again keeps the containers, volume and data unchanged.

![Verification result: 10 passed](docs/screenshots/verify.png)

## Results

Run on macOS with Docker Desktop (engine 29.9.3, Compose v5.7.1), November 2026. Personal
identifiers are masked in the screenshots.

| Test | Result |
|---|---|
| Deploy and access from two clients | PASS |
| Write and read one record | PASS |
| Replace the container: new ID, same data | PASS |
| Upgrade 6.14.1 → 6.17.0, same data | PASS |
| Separate cache write and read | PASS |
| Cache failure and recovery | PASS |
| Backup and restore into a new volume | PASS |
| Automated checks | 10/10 PASS |
| Negative test (expects the old version) | 8 PASS, 2 FAIL, as intended |
| Apply the same configuration again | nothing changed |

![Running containers](docs/screenshots/docker-ps.png)

## Problems I solved

| Problem | Cause and fix |
|---|---|
| `command not found: docker` | The Docker Desktop first-start setup was not finished. |
| A failed cache write returned HTTP 200 | Podinfo reports the error inside the response body. The scripts require HTTP 202. |
| The log did not show some `docker run` options that were really used | Fixed the printed text and repeated the backup test with a clean restore volume. |
| The browser downloaded a stored record instead of showing it | Stored data is sent as `application/octet-stream`; `curl` displays it. |

## Run it yourself

Requirements: Docker with Compose v2 or newer, `bash`, `curl`, `cmp`, `shasum`, `tar`, and free ports
9898 and 9899. Tested on macOS only.

```bash
cp deployment/.env.example deployment/.env
bash scripts/00_check_env.sh
bash scripts/01_deploy.sh
bash scripts/02_write_record.sh
bash scripts/03_replace.sh
bash scripts/04_upgrade.sh
bash scripts/05_cache.sh
bash scripts/06_failure.sh
bash scripts/07_backup_restore.sh
bash scripts/08_verify.sh
bash scripts/09_reapply.sh
```

Run them in this order. Each script saves its output in `evidence/` (ignored by Git).
`02_write_record.sh` and `04_upgrade.sh` run only once on the same data.

To see the verification fail on purpose, after the upgrade:

```bash
EXPECTED_VERSION=6.14.1 EVIDENCE_NAME=verify_expected_fail bash scripts/08_verify.sh
```

## Cleanup

| Goal | Command |
|---|---|
| Stop, keep data | `docker compose -f deployment/compose.yaml stop` |
| Remove containers, keep data | `docker compose -f deployment/compose.yaml down` |
| Remove the restore instance | `docker compose --env-file deployment/.env -f deployment/compose.restore.yaml down` |
| Delete the restore volume | `docker volume rm mst-restore-data` |
| Delete the main data | `docker compose -f deployment/compose.yaml down -v` |

Never start an older version on a volume that already holds upgraded data.

## Limitations and next steps

This is a single-host lab. It has no authentication or TLS and relies on loopback binding and the
Docker network for isolation. The backup is manual, stays on the same computer and needs a short
stop of the application.

For production I would add TLS and authentication, scheduled and tested off-host backups,
monitoring and alerting, several replicas with replicated storage and a load balancer, and images
pinned by digest.

## Credits

[Podinfo](https://github.com/stefanprodan/podinfo) by Stefan Prodan and
[Valkey](https://github.com/valkey-io/valkey) are used as official container images. Their source
code is not modified or included here.
