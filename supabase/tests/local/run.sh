#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Run the database tests on a throwaway LOCAL Postgres database.
#
#   ADMIN_DB_URL=postgres://postgres@localhost:5432/postgres \
#     bash supabase/tests/local/run.sh
#
# Creates a scratch database, loads the Supabase stand-in, applies every
# migration in order, runs the tests, then drops the scratch database.
# Never point ADMIN_DB_URL at a Supabase project.
# -----------------------------------------------------------------------------
set -euo pipefail

ADMIN_DB_URL="${ADMIN_DB_URL:-postgres://postgres@localhost:5432/postgres}"
TEST_DB="${TEST_DB:-wear_or_where_test}"
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"

case "$ADMIN_DB_URL" in
  *supabase.co*|*supabase.com*|*pooler.supabase*)
    echo "Refusing to run: ADMIN_DB_URL points at Supabase. Use a local Postgres." >&2
    exit 1 ;;
esac

# Build the scratch DB URL by swapping the database name in ADMIN_DB_URL
# (keeps any ?query parameters such as host/port).
BASE="${ADMIN_DB_URL%%\?*}"
QUERY="${ADMIN_DB_URL#"$BASE"}"
TEST_DB_URL="${BASE%/*}/${TEST_DB}${QUERY}"

psql "$ADMIN_DB_URL" -v ON_ERROR_STOP=1 -q -c "drop database if exists ${TEST_DB}" -c "create database ${TEST_DB}"
trap 'psql "$ADMIN_DB_URL" -q -c "drop database if exists ${TEST_DB}" >/dev/null 2>&1 || true' EXIT

psql "$TEST_DB_URL" -v ON_ERROR_STOP=1 -q -f "$ROOT/supabase/tests/local/supabase_mock.sql"
for f in "$ROOT"/supabase/migrations/*.sql; do
  echo "applying $(basename "$f")"
  psql "$TEST_DB_URL" -v ON_ERROR_STOP=1 -q -f "$f"
done
for f in "$ROOT"/supabase/tests/*_test.sql; do
  echo "running $(basename "$f")"
  psql "$TEST_DB_URL" -v ON_ERROR_STOP=1 -q -f "$f"
done
