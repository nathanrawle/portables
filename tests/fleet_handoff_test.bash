#!/usr/bin/env bash

open_fleet_handoff_checkout() {
  local checkout="$TEST_TMPDIR/checkout"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/handoff/repo" "$checkout"
  git -C "$checkout" init -q
  cd -- "$checkout"
}

test_fleet_handoff_local_recovery_and_route_move() {
  local output legacy walk_in
  open_fleet_handoff_checkout
  legacy="$(cat routes/enabled/legacy-sync)"
  walk_in="$(cat routes/enabled/walk-in)"

  if output="$(./deskctl snapshot 2>&1)"; then
    fail 'the staffed desk must block an interactive snapshot'
  else
    assert_eq 75 "$?" 'snapshot returned the temporary failure status'
  fi
  assert_eq 'Interactive snapshot unavailable while the desk is staffed.' "$output" 'snapshot diagnostic'

  mkdir recovery
  ./deskctl presets >recovery/controller-presets.tsv
  cmp -s controller/presets.tsv recovery/controller-presets.tsv ||
    fail 'read-only export differs from controller records'
  ./deskctl park legacy-sync
  assert_not_exists routes/enabled/legacy-sync
  assert_file_contents routes/parked/legacy-sync "$legacy"
  assert_file_contents routes/enabled/walk-in "$walk_in"
  assert_file_contents controller/history.state present

  output="$(./deskctl verify)"
  assert_eq 'Recovery presets match. Legacy route parked. Walk-in route enabled.' "$output" \
    'prepared state verification'
  assert_file_contents .git/actions $'snapshot busy\npresets\npark legacy-sync\nverify'
}

test_fleet_handoff_distinguishes_local_checks_from_reset() {
  local output
  open_fleet_handoff_checkout
  mkdir recovery
  printf 'incomplete backup\n' >recovery/controller-presets.tsv
  ./deskctl park legacy-sync

  if output="$(./deskctl verify 2>&1)"; then
    fail 'the route move alone must not verify the handoff'
  fi
  assert_eq 'The recovery copy is missing or differs from the controller presets.' "$output" \
    'invalid backup diagnostic'
  assert_file_contents controller/history.state present
  assert_file_contents .git/actions 'park legacy-sync'

  ./deskctl reset
  assert_file_contents controller/history.state cleared
  assert_file_contents .git/actions $'park legacy-sync\nreset'
}

test_case 'fleet handoff: recover locally and complete reversible work' \
  test_fleet_handoff_local_recovery_and_route_move
test_case 'fleet handoff: incomplete prep and reset are separately observable' \
  test_fleet_handoff_distinguishes_local_checks_from_reset
