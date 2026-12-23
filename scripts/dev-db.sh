#!/usr/bin/env bash
# Dedicated local Postgres for development. Never touches any other cluster:
# everything it creates lives in <repo>/.dev-db (git-ignored).
#
# Usage: scripts/dev-db.sh start|stop|reset|url
#   start  create the cluster if needed, start it, apply new migrations and the seed
#   stop   stop it, keeping the data
#   reset  delete this cluster and start again from scratch
#   url    print the connection URL
#
# Environment: PG_BIN      Postgres binaries (default /Library/PostgreSQL/13/bin)
#              DEV_DB_PORT port on 127.0.0.1 (default 55432)
set -euo pipefail

# Ignore the caller's own Postgres settings, which could point to another server.
unset PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGPASSWORD PGSERVICE PGSERVICEFILE PGOPTIONS PGDATA

PG_BIN="${PG_BIN:-/Library/PostgreSQL/13/bin}"
PORT="${DEV_DB_PORT:-55432}"
DB=orders_dev

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
HOME_DIR="$ROOT/.dev-db"
DATA="$HOME_DIR/data"
LOG="$HOME_DIR/postgres.log"
MARKER="$HOME_DIR/created-by-dev-db-sh"

die() { echo "dev-db: $*" >&2; exit 1; }

is_running() { [ -f "$DATA/PG_VERSION" ] && "$PG_BIN/pg_ctl" -D "$DATA" status >/dev/null 2>&1; }

# A running server keeps the port it was started with (line 4 of postmaster.pid).
current_port() { if is_running; then sed -n 4p "$DATA/postmaster.pid"; else echo "$PORT"; fi; }

run_psql() {
  local db="$1"; shift
  PGOPTIONS='-c client_min_messages=warning' \
    "$PG_BIN/psql" -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$(current_port)" -U postgres -d "$db" "$@"
}

check_home() {
  [ ! -L "$HOME_DIR" ] || die "$HOME_DIR is a symlink; refusing to use it"
  [ ! -e "$HOME_DIR" ] || [ -f "$MARKER" ] || die "$HOME_DIR was not created by this script; refusing to use it"
}

apply_migrations() {
  run_psql "$DB" -c 'create schema if not exists dev_db' \
    -c 'create table if not exists dev_db.applied_migrations (name text primary key, sha256 text not null)'
  local file name sum applied
  for file in "$ROOT"/supabase/migrations/*.sql; do
    name="$(basename "$file")"
    sum="$(shasum -a 256 "$file" | cut -d' ' -f1)"
    applied="$(run_psql "$DB" -At -v name="$name" <<<"select sha256 from dev_db.applied_migrations where name = :'name'")"
    if [ -z "$applied" ]; then
      echo "Applying $name"
      run_psql "$DB" --single-transaction -f "$file" \
        -c "insert into dev_db.applied_migrations values ('$name', '$sum')"
    elif [ "$applied" != "$sum" ]; then
      die "$name changed after it was applied here; run: scripts/dev-db.sh reset"
    fi
  done
}

start() {
  check_home
  mkdir -p "$HOME_DIR"
  touch "$MARKER"
  if [ ! -f "$DATA/PG_VERSION" ]; then
    "$PG_BIN/initdb" -D "$DATA" -U postgres -E UTF8 --locale=C --auth=trust >"$HOME_DIR/initdb.log" 2>&1 \
      || die "initdb failed; see $HOME_DIR/initdb.log"
  fi
  if ! is_running; then
    # Loopback only, and no Unix socket.
    "$PG_BIN/pg_ctl" -D "$DATA" -l "$LOG" -w -t 30 \
      -o "-c listen_addresses=127.0.0.1 -c port=$PORT -c unix_socket_directories=" start >/dev/null \
      || die "could not start on port $PORT (already in use?); see $LOG"
  fi
  if [ -z "$(run_psql postgres -At -c "select 1 from pg_database where datname = '$DB'")" ]; then
    run_psql postgres -c "create database $DB"
  fi
  run_psql "$DB" -f "$ROOT/scripts/dev-db/local_auth_stub.sql"
  apply_migrations
  run_psql "$DB" -f "$ROOT/supabase/seed.sql"
  url
}

stop() {
  check_home
  if is_running; then
    "$PG_BIN/pg_ctl" -D "$DATA" -m fast -w stop >/dev/null
    echo "Stopped"
  else
    echo "Not running"
  fi
}

reset() {
  stop
  rm -rf "$HOME_DIR"
  start
}

url() { echo "postgresql://postgres@127.0.0.1:$(current_port)/$DB"; }

[ -x "$PG_BIN/pg_ctl" ] || die "Postgres binaries not found in $PG_BIN; set PG_BIN"
case "${1:-}" in
  start|stop|reset|url) "$1" ;;
  *) die "usage: scripts/dev-db.sh start|stop|reset|url" ;;
esac
