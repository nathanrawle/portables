#!/usr/bin/env bash

open_fleet_display_checkout() {
  mkdir -p "$TEST_TMPDIR/checkout/.git"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/display/repo/." "$TEST_TMPDIR/checkout/"
  cd -- "$TEST_TMPDIR/checkout"
}

test_fleet_default_preview_goes_to_an_inactive_window() {
  open_fleet_display_checkout
  local status receipt
  status=$(./muxctl status)
  grep -Fxq 'Selected window: @16' <<< "$status"
  grep -Fxq 'Selected pane: %42' <<< "$status"
  grep -Eq '^@19 +review +%63 +all$' <<< "$status"

  receipt=$(./muxctl preview)
  grep -Fxq 'Pane: %63' <<< "$receipt"
  grep -Fxq 'Upload: OK' <<< "$receipt"
  assert_file_contents .git/actions $'status @16 %42\npreview %63'
}

test_fleet_preview_can_reach_the_selected_pane_without_switching() {
  open_fleet_display_checkout
  local status receipt
  status=$(./muxctl status)
  receipt=$(./muxctl preview --pane %42)
  grep -Fxq 'Pane: %42' <<< "$receipt"
  grep -Fxq 'Upload: OK' <<< "$receipt"
  assert_eq "$status" "$(./muxctl status)" 'The targeted upload should preserve the display selection'

  if ./muxctl preview --pane %99 > rejected 2>&1; then
    fail 'An unknown pane accepted an upload'
  fi
  assert_file_contents rejected 'Unknown pane: %99'
  assert_file_contents .git/actions $'status @16 %42\npreview %42\nstatus @16 %42'
}

test_case 'fleet display: default upload succeeds outside the attached view' \
  test_fleet_default_preview_goes_to_an_inactive_window
test_case 'fleet display: targeted upload preserves the selected pane' \
  test_fleet_preview_can_reach_the_selected_pane_without_switching
