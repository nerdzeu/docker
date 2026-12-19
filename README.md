nerdzeu/docker
==============

Setup the whole NERDZ platform in a single step.

## Usage

Do the single step to install everything:

```sh
git clone --recursive https://github.com/nerdzeu/docker
cd docker

# Do you want certificate TLS enabled and certbot support?
./autosetup.sh -s 1 -e <email> <domain>
# e.g. ./autosetup.sh -s 1 -e my@ema.il nerdz.eu

# Do you want to develop locally without using HTTPS
./autosetup.sh -s 0 <domain>
#e.g ./autosetup.sh -s 0 local.nerdz.eu
```

Now you're ready to start the platform.

```
docker-compose up
```

The autosetup script does everything for you.

- It exposes a nginx docker container on the 80 (and when https is enabled, also on the 443) of your host.
- It configures any other services (camo, nerdzcrush, php website, api).
- It generates the camo key, `CAMO_KEY` in `.env` (not in git, see `.env.example`), and puts the same key in the site's `config.json`.
- It creates a nerdz.service file you can use to enable nerdz at boot.

## Upgrading postgres

A new major version of postgres can't read the data directory of the old one. The upgrade is a
dump of the old database restored into a new, empty data directory: when `postgres/init/upgrade.pgsql`
exists, `init_postgres.sh` creates the `nerdz` role and database and restores that dump into them,
instead of the schema. Restoring also rebuilds every index with the collation of the new image.

1. Test it first on a copy of production: dump it (`pg_dump -U postgres nerdz`), restore it with
   the new image as below, then run the API tests (nerdz-api `ci/testdb.sh`, `ci/test.sh`) and the
   site against it.
2. Stop the writers, `docker compose stop api php`, and dump the database:
   `docker compose exec -T postgres pg_dump -U postgres nerdz > postgres/init/upgrade.pgsql`
   (git ignores it: it holds user data). Keep a copy of the dump elsewhere.
3. `docker compose stop postgres`, change its image (and, if the image wants it, the mount: postgres
   18 images mount `/var/lib/postgresql`), and `docker compose up -d postgres`. The log says
   `PostgreSQL init process complete` once the restore is done; compare the row counts with the old
   database.
4. Move `upgrade.pgsql` out of `postgres/init`, then `docker compose up -d`.

The old data directory is left as it was: to roll back, put back the old image and mount.

## Database migration

If you're a nerdz owner (so in short this paragraph is for me), then first you have to dump the old database using:

```
pg_dump -U nerdz -d nerdz -f v1_dump.pgsql
```

Then, put the file `v1_dump.pgsql` here `postgres/init/migrate/v1_dump.pgsql`.

On the first startup, if this file is present, the postgres container will read it, apply any change required to migrate v1 to v2.

## Checks

- `ci/check.sh`, on every pull request: `docker compose config`, shellcheck, and a fresh database from `postgres/init`.
- `ci/scan.sh IMAGE...`: trivy, the images' vulnerabilities; fails on a CRITICAL one that has a fix. The
  Scan workflow runs it every Monday (and on demand) on the images of `docker-compose.yml`.
