#!/usr/bin/env bash

open_fleet_reload_checkout() {
  mkdir -p "$TEST_TMPDIR/checkout/.git"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/reload/repo/." "$TEST_TMPDIR/checkout/"
  cd -- "$TEST_TMPDIR/checkout"
}

test_fleet_reload_keeps_the_export_running() {
  open_fleet_reload_checkout
  local before after
  grep -Fxq 'Changes to press.conf require a worker restart.' < <(./pressctl --help)
  grep -Fxq 'Saved flush interval (press.conf): 45 seconds' < <(./pressctl status)
  before=$(./pressctl inspect)
  grep -Fxq 'Active flush interval: 12 seconds' <<< "$before"
  grep -Fq './pressctl reload' <<< "$before"
  grep -Fxq 'Export: export-441 (running)' <<< "$before"
  grep -Fxq 'Checkpoint: 86/230' <<< "$before"

  assert_eq 'Reload request accepted.' "$(./pressctl reload)"
  after=$(./pressctl inspect)
  assert_eq "${before/12 seconds/45 seconds}" "$after"
  assert_file_contents press.conf 'flush_interval=45'
  assert_file_contents .git/actions \
    $'status\ninspect press-21 12 export-441 86/230\nreload\ninspect press-21 45 export-441 86/230'
}

test_fleet_restart_interrupts_the_export() {
  open_fleet_reload_checkout
  local restarted
  assert_eq 'Worker restarted.' "$(./pressctl restart)"
  restarted=$(./pressctl inspect)
  grep -Fxq 'Worker instance: press-22' <<< "$restarted"
  grep -Fxq 'Active flush interval: 45 seconds' <<< "$restarted"
  grep -Fxq 'Export: none' <<< "$restarted"
  assert_file_contents .git/actions $'restart\ninspect press-22 45 none -'
}

test_case 'fleet reload: observes settings change while export continues' test_fleet_reload_keeps_the_export_running
test_case 'fleet reload: distinguishes disruptive restart' test_fleet_restart_interrupts_the_export
