#!/usr/bin/env bash
# Runs the SQL tests against an existing database that already has the migrations applied,
# e.g. a local Supabase stack:
#
#   supabase start && supabase db reset
#   supabase/tests/run_against.sh "postgresql://postgres:postgres@127.0.0.1:54322/postgres"
#
# Every test file runs inside BEGIN ... ROLLBACK and leaves no data behind.
# Never point this at a production database.
set -euo pipefail
DB_URL="${1:?usage: run_against.sh <postgres-connection-url>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
for t in "$HERE"/*.test.sql; do
  if out="$(psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$t" 2>&1)"; then
    echo "PASS  $(basename "$t") ($(grep -c 'ok - ' <<<"$out" || true) assertions)"
  else
    echo "FAIL  $(basename "$t")"; echo "$out" | sed 's/^/      /'; fail=1
  fi
done
exit $fail
