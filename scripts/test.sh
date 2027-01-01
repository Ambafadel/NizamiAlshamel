#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
#  تشغيل الاختبارات — test runner
#
#  Usage:
#    ./scripts/test.sh                  # against $PG* env (or docker compose)
#    DATABASE_URL=... ./scripts/test.sh
#
#  Requires psql on PATH (or set PSQL=/path/to/psql).
# ═══════════════════════════════════════════════════════════════════════════
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PSQL=${PSQL:-psql}
export PGDATABASE=${PGDATABASE:-nizami_test}

if [ -n "${DATABASE_URL:-}" ]; then
  PSQL_ARGS=(-d "$DATABASE_URL")
else
  PSQL_ARGS=()
fi
PSQL_ARGS+=(-v ON_ERROR_STOP=1 -q)

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
bold()  { printf '\033[1m%s\033[0m\n' "$*"; }

bold "▶ إعادة إنشاء قاعدة الاختبار / recreating test database"
$PSQL "${PSQL_ARGS[@]}" -d postgres -c "drop database if exists \"$PGDATABASE\";" >/dev/null 2>&1
$PSQL "${PSQL_ARGS[@]}" -d postgres -c "create database \"$PGDATABASE\";" >/dev/null \
  || { red "cannot create database $PGDATABASE"; exit 1; }

bold "▶ تطبيق الترحيلات / applying migrations"
for f in supabase/migrations/*.sql; do
  if ! $PSQL "${PSQL_ARGS[@]}" -f "$f" >/tmp/mig.log 2>&1; then
    red "MIGRATION FAILED: $f"
    cat /tmp/mig.log
    exit 1
  fi
  echo "   ✓ $(basename "$f")"
done

bold "▶ اختبارات الثوابت / invariant tests"
# Run once and keep the exit code: piping into grep would mask it.
if $PSQL "${PSQL_ARGS[@]}" -f supabase/tests/01_invariants_test.sql >/tmp/inv.out 2>&1; then
  grep -E '^(NOTICE|─|✅)' /tmp/inv.out | sed 's/^NOTICE:  /   ✓ /'
else
  grep -E '^(NOTICE|ERROR|─)' /tmp/inv.out | sed 's/^NOTICE:  /   ✓ /' | tail -25
  red "invariant tests FAILED"
  exit 1
fi

bold "▶ حالات يجب أن تُرفض / expected failures (commit-time constraints)"
FAILED=0
for f in supabase/tests/expected_failures/*.sql; do
  expect=$(sed -n 's/^-- expect-sqlstate: *//p' "$f" | head -1)
  if $PSQL "${PSQL_ARGS[@]}" -f "$f" >/tmp/xfail.log 2>&1; then
    red "  ✗ $(basename "$f") — was ACCEPTED but must be rejected"
    FAILED=1
  elif grep -q "ERROR:  $expect" /tmp/xfail.log; then
    green "  ✓ $(basename "$f") — rejected with $expect"
  else
    red "  ✗ $(basename "$f") — failed with the wrong error:"
    grep -m2 'ERROR' /tmp/xfail.log
    FAILED=1
  fi
done
[ "$FAILED" -eq 0 ] || exit 1

bold "▶ اختبار التزامن / concurrency"
DATABASE_URL="${DATABASE_URL:-}" ./supabase/tests/03_concurrency_test.sh || exit 1

echo
green "✅ كل الاختبارات نجحت — all tests passed"
