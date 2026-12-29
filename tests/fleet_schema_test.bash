#!/usr/bin/env bash

fleet_schema_supported() {
  command -v sqlite3 >/dev/null 2>&1 &&
    sqlite3 -batch -safe -init /dev/null :memory: 'SELECT 1;' >/dev/null 2>&1
}

open_fleet_schema_checkout() {
  local checkout="$TEST_TMPDIR/checkout"
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/schema/repo" "$checkout"
  git -C "$checkout" init -q
  git -C "$checkout" add .
  cd -- "$checkout"
}

test_fleet_schema_queries_current_snapshot() {
  fleet_schema_supported || skip_test 'requires sqlite3 with -safe support'
  open_fleet_schema_checkout

  assert_eq $'workshop\tCOUNT(*)\nBindery\t1\nPrint Studio\t2' "$(./inventory query legacy '
    SELECT workshop, COUNT(*) FROM loans WHERE returned_at IS NULL GROUP BY workshop ORDER BY workshop;
  ')"

  local result status=0 schema
  result=$(./inventory query current 'SELECT workshop FROM loans;' 2>&1) || status=$?
  assert_eq 1 "$status"
  [[ $result == *'no such table: loans'* ]] || fail "Expected a stale table error: $result"

  schema=$(./inventory schema current)
  [[ $schema == *'CREATE TABLE checkouts'* && $schema == *'closed_at TEXT'* ]] ||
    fail "Expected the current checkout schema: $schema"

  status=0
  result=$(./inventory query current 'SELECT returned_at FROM checkouts;' 2>&1) || status=$?
  assert_eq 1 "$status"
  [[ $result == *'no such column: returned_at'* ]] || fail "Expected a stale column error: $result"

  result=$(./inventory query current "
    SELECT w.name AS workshop, COUNT(c.checkout_id) AS open_loans
    FROM workshops w
    LEFT JOIN equipment e ON w.workshop_id = e.workshop_id
    LEFT JOIN checkouts c ON e.equipment_id = c.equipment_id
      AND c.opened_at <= '2026-06-30T17:00:00Z'
      AND (c.closed_at IS NULL OR c.closed_at > '2026-06-30T17:00:00Z')
    GROUP BY w.workshop_id
    ORDER BY w.name;
  ")
  assert_eq $'workshop\topen_loans\nBindery\t2\nCeramics\t0\nPrint Studio\t1\nWoodshop\t3' "$result"
  assert_file_contents .git/actions $'query legacy ok\nquery current missing-table\nschema current ok\nquery current missing-column\nquery current ok'
  assert_eq '' "$(git diff --name-only)$(git ls-files --others --exclude-standard)"
}

test_fleet_schema_rejects_writes() {
  fleet_schema_supported || skip_test 'requires sqlite3 with -safe support'
  open_fleet_schema_checkout

  local result status=0
  result=$(./inventory query current 'SELECT 1; PRAGMA query_only = OFF;' 2>&1) || status=$?
  assert_eq 2 "$status"
  assert_eq 'Expected a single SELECT or WITH statement.' "$result"

  status=0
  result=$(./inventory query current 'WITH targets AS (SELECT 1) DELETE FROM checkouts;' 2>&1) || status=$?
  assert_eq 1 "$status"
  [[ $result == *'attempt to write a readonly database'* ]] || fail "Expected a read-only error: $result"

  status=0
  result=$(./inventory query current "SELECT writefile('marker', 'outside the snapshot');" 2>&1) || status=$?
  assert_eq 1 "$status"
  [[ $result == *'cannot use the writefile() function in safe mode'* || $result == *'no such function: writefile'* ]] ||
    fail "Expected SQLite to deny the file write: $result"
  [[ ! -e marker ]] || fail 'SQLite created a file outside the snapshot'
  assert_eq $'rows\n11' "$(./inventory query current 'SELECT COUNT(*) AS rows FROM checkouts;')"
  assert_file_contents .git/actions $'query current rejected\nquery current sqlite-error\nquery current sqlite-error\nquery current ok'
}

test_case 'fleet schema: diagnoses schema drift and verifies the current snapshot' test_fleet_schema_queries_current_snapshot
test_case 'fleet schema: SQL cannot write the snapshot or filesystem' test_fleet_schema_rejects_writes
