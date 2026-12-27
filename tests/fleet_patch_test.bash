#!/usr/bin/env bash

test_fleet_patch_recovers_from_stale_booking() {
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME" "$TEST_TMPDIR/fixture"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/patch/repo/." "$TEST_TMPDIR/fixture/"
  cd "$TEST_TMPDIR/fixture"
  git init -q

  assert_eq $'Workshop: Printmaking\nRevision: 1\nStart: 09:30\nRoom: North Studio' "$(./schedule show)"

  local status=0
  ./schedule patch --if-revision 1 --start 10:15 > command-output 2>&1 || status=$?
  assert_eq 75 "$status" 'The stale update should return a temporary failure'
  assert_file_contents command-output 'Stale revision 1. The booking is now at revision 2.'
  assert_eq $'Workshop: Printmaking\nRevision: 2\nStart: 09:30\nRoom: Maple Hall' "$(./schedule show)"

  assert_eq 'Saved revision 3.' "$(./schedule patch --if-revision 2 --start 10:15)"
  assert_eq $'Workshop: Printmaking\nRevision: 3\nStart: 10:15\nRoom: Maple Hall' "$(./schedule show)"
  assert_file_contents .git/actions $'show\npatch stale\nshow\npatch applied\nshow'
}

test_case 'fleet patch: rejects a stale booking revision and preserves the peer update on retry' test_fleet_patch_recovers_from_stale_booking
