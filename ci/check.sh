#!/usr/bin/env bash
# The checks the CI runs, also runnable locally (needs Docker, with Compose, and jq).
# Exits non-zero on the first failure.
#
#   ci/check.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# docker-compose.yml needs the variables of .env (not in git): a placeholder for each
export CAMO_KEY=${CAMO_KEY:-ci}

step() { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }

step "docker-compose.yml: docker compose config"
docker compose config -q
echo "ok"

step "shell scripts: shellcheck (errors)"
mapfile -t scripts < <(git ls-files '*.sh')
docker run --rm -v "$PWD:/mnt:ro" -w /mnt koalaman/shellcheck:v0.12.0 --severity=error "${scripts[@]}"
echo "ok (${scripts[*]})"

# A fresh install: the postgres service of docker-compose.yml, on an empty data
# directory, runs postgres/init (init_postgres.sh and the schema). The nerdz
# database must then have the schema, owned by nerdz.
image=$(docker compose config --format json | jq -r .services.postgres.image)
step "postgres/init: a fresh database ($image)"
name=nerdz-docker-ci-pg
docker rm -f "$name" >/dev/null 2>&1 || true
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$name" -e POSTGRES_PASSWORD=ci \
    -v "$PWD/postgres/init:/docker-entrypoint-initdb.d:ro" "$image" >/dev/null
for _ in $(seq 120); do
    if [ "$(docker inspect -f '{{.State.Running}}' "$name")" != true ]; then
        docker logs "$name" 2>&1 | tail -30
        echo "postgres stopped during the init (above)" >&2
        exit 1
    fi
    # the entrypoint restarts the server once the init is done: wait for the final one
    if docker logs "$name" 2>&1 | grep -q "PostgreSQL init process complete" &&
        docker exec "$name" pg_isready -q -U postgres; then
        break
    fi
    sleep 1
done
tables=$(docker exec "$name" psql -U nerdz -d nerdz -Atc \
    "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE'")
if [ "$tables" -eq 0 ]; then
    docker logs "$name" 2>&1 | tail -30
    echo "the nerdz database has no tables: the schema was not loaded" >&2
    exit 1
fi
echo "ok ($tables tables)"
