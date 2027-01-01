#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
#  اختبار التزامن — Concurrency test for the stock guard
#  Proves that two simultaneous dispatches cannot both pass the check that
#  only exists in the application layer.
#
#  Uses the connection from PG* environment variables.
# ═══════════════════════════════════════════════════════════════════════════
set -uo pipefail

PSQL=${PSQL:-psql}
PSQL_ARGS=${PSQL_ARGS:-"-v ON_ERROR_STOP=1 -tAq"}

fail() { echo "FAIL · $*" >&2; exit 1; }

echo '── التزامن: صرفان متزامنان على نفس المفتاح ──'

# A dedicated key so this test never depends on the fixtures of other tests.
KEY=$($PSQL $PSQL_ARGS -c "
  select ensure_stock_key('CM', '4_6', 'كيس 10kg');
" 2>/dev/null) || fail "could not create a stock key"
KEY=$(echo "$KEY" | tr -d '[:space:]')
[ -n "$KEY" ] || fail "empty stock key"

$PSQL $PSQL_ARGS -c "
  select adjust_stock('$KEY'::uuid, 'packed', 1000, 'اختبار التزامن');
" >/dev/null 2>&1 || fail "could not seed packed stock"

BEFORE=$($PSQL $PSQL_ARGS -c "select qty_kg from stock_balances where stock_key_id='$KEY' and bucket='packed';")
echo "   الرصيد الابتدائي / starting balance: $BEFORE kg"
[ "$BEFORE" = "1000.000" ] || fail "expected 1000.000, got $BEFORE"

# Session A: takes a 700 kg dispatch and holds the transaction open for 2s,
# which is exactly the window in which session B would read a stale balance.
$PSQL -v ON_ERROR_STOP=1 -tAq -c "
  begin;
  insert into stock_movements (stock_key_id, bucket, kind, qty_delta, source_type, source_id)
  values ('$KEY'::uuid, 'packed', 'dispatch', -700, 'concurrency_a', gen_random_uuid());
  select pg_sleep(2);
  commit;
" >/tmp/conc_a.log 2>&1 &
A_PID=$!

sleep 0.8

# Session B: same 700 kg. Without a row lock both sessions read 1000 kg and
# both succeed, leaving the stock at -400 kg.
set +e
$PSQL -v ON_ERROR_STOP=1 -tAq -c "
  insert into stock_movements (stock_key_id, bucket, kind, qty_delta, source_type, source_id)
  values ('$KEY'::uuid, 'packed', 'dispatch', -700, 'concurrency_b', gen_random_uuid());
" >/tmp/conc_b.log 2>&1
B_STATUS=$?
set -e

wait $A_PID || fail "session A should have succeeded"

AFTER=$($PSQL $PSQL_ARGS -c "select qty_kg from stock_balances where stock_key_id='$KEY' and bucket='packed';")
echo "   الرصيد النهائي / final balance:    $AFTER kg"

[ "$B_STATUS" -ne 0 ] || fail "session B was allowed to oversell (final balance would be negative)"
grep -q 'insufficient stock' /tmp/conc_b.log || fail "session B failed for the wrong reason: $(cat /tmp/conc_b.log)"
[ "$AFTER" = "300.000" ] || fail "expected 300.000 after one successful dispatch, got $AFTER"

# Clean up so the test can be re-run.
$PSQL $PSQL_ARGS -c "
  delete from stock_movements where stock_key_id='$KEY'::uuid;  -- allowed: run as owner
  select rebuild_stock_balances();
" >/dev/null 2>&1 || true

echo 'ok   · المزامنة سليمة: صرف واحد فقط نجح والرصيد 300 كجم'
echo '✅ اختبار التزامن نجح — concurrency test passed'
