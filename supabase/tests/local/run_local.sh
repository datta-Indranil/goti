#!/usr/bin/env bash
# Runs the GOTI migrations and SQL tests against a throw-away PostgreSQL cluster.
#
#   supabase/tests/local/run_local.sh
#
# Requires PostgreSQL 15+ server binaries (initdb, pg_ctl, postgres, psql). If the PostGIS
# extension is not installed, the spatial migration is skipped and reported as SKIPPED.
# The Supabase-specific parts (auth.users, auth.uid(), storage.*) come from supabase_shim.sql.
#
# For a real Supabase stack use instead:  supabase db reset && supabase/tests/run_against.sh "$DB_URL"
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"           # supabase/
PG_BIN="${PG_BIN:-$(dirname "$(command -v initdb 2>/dev/null || ls -d /usr/lib/postgresql/*/bin/initdb | sort -V | tail -1)")}"

RUN=()
if [ "$(id -u)" = "0" ]; then
  # initdb refuses to run as root; use the postgres system account.
  RUN=(runuser -u postgres --)
fi

WORK="$(mktemp -d /tmp/goti-pg.XXXXXX)"
[ ${#RUN[@]} -gt 0 ] && chown postgres "$WORK"
cleanup() {
  "${RUN[@]}" "$PG_BIN/pg_ctl" -D "$WORK/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

"${RUN[@]}" "$PG_BIN/initdb" -D "$WORK/data" -U postgres --auth=trust -E UTF8 >/dev/null
"${RUN[@]}" "$PG_BIN/pg_ctl" -D "$WORK/data" -w -l "$WORK/server.log" \
  -o "-k $WORK -c listen_addresses='' -c fsync=off" start >/dev/null

PSQL=("${RUN[@]}" "$PG_BIN/psql" -h "$WORK" -U postgres -X -q -v ON_ERROR_STOP=1)
"${PSQL[@]}" -d postgres -c "create database goti_test" >/dev/null
DB=("${PSQL[@]}" -d goti_test)

echo "PostgreSQL: $("${DB[@]}" -At -c 'show server_version')"
"${DB[@]}" -f "$HERE/supabase_shim.sql" >/dev/null

HAS_POSTGIS="$("${DB[@]}" -At -c "select count(*) from pg_available_extensions where name = 'postgis'")"
if [[ "${REQUIRE_POSTGIS:-0}" == "1" && "$HAS_POSTGIS" == "0" ]]; then
  echo "PostGIS is required (REQUIRE_POSTGIS=1) but not installed" >&2
  exit 1
fi

for m in "$ROOT"/migrations/*.sql; do
  name="$(basename "$m")"
  if [[ "$name" == *spatial* && "$HAS_POSTGIS" == "0" ]]; then
    echo "SKIPPED  migration $name (PostGIS not installed here)"
    continue
  fi
  "${DB[@]}" -f "$m" >/dev/null
  echo "APPLIED  migration $name"
done

pass=0; fail=0
for t in "$ROOT"/tests/*.test.sql; do
  name="$(basename "$t")"
  if [[ "$name" == *spatial* && "$HAS_POSTGIS" == "0" ]]; then
    echo "SKIPPED  $name (PostGIS not installed here)"
    continue
  fi
  if out="$("${DB[@]}" -f "$t" 2>&1)"; then
    n="$(grep -c 'ok - ' <<<"$out" || true)"
    echo "PASS     $name ($n assertions)"
    pass=$((pass + 1))
  else
    echo "FAIL     $name"
    echo "$out" | sed 's/^/         /'
    fail=$((fail + 1))
  fi
done

echo "Test files: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
