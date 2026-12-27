#!/usr/bin/env bash

open_fleet_pane_checkout() {
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME" "$TEST_TMPDIR/checkout"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/pane/repo/." "$TEST_TMPDIR/checkout/"
  cd -- "$TEST_TMPDIR/checkout"
  git init -q
}

test_fleet_pane_reads_from_the_request_origin() {
  open_fleet_pane_checkout
  unset TMUX TMUX_PANE

  assert_eq 'Attached display: lantern-lab / @7 (balcony) / %44' "$(./console status)"
  assert_eq 'Request origin: lantern-lab / @3 (rehearsal) / %24' "$(./console origin)"

  local layout
  layout=$'Pane  Process  Left  Top  Width  Height\n%21   editor     60    0     60      18'
  layout+=$'\n%22   shell       0    0     60      36\n%24   chat       60   18     60      18'
  assert_eq "$layout" "$(./console panes @3)"
  assert_eq $'Pane: %21\nFile: cues/act-two.tsv\nCursor line: 24\nUnsaved changes: yes' \
    "$(./console inspect %21)"
  assert_file_contents .git/actions $'status @7 %44\norigin @3 %24\npanes @3\ninspect %21'
}

test_fleet_pane_distinguishes_focus_and_mutating_input() {
  open_fleet_pane_checkout

  assert_eq $'Pane: %44\nFile: cues/load-in.tsv\nCursor line: 7\nUnsaved changes: no' \
    "$(./console inspect)"
  assert_eq 'Simulated input to %44: buffer changed' "$(./console send Inspect)"
  assert_eq $'Pane: %44\nFile: cues/load-in.tsv\nCursor line: 7\nUnsaved changes: yes' \
    "$(./console inspect %44)"
  assert_file_contents .git/actions $'inspect %44\nsend %44 buffer changed\ninspect %44'
  assert_eq $'?? README.md\n?? console' "$(git status --porcelain)" \
    'Simulated input changes only the local mock action log'
}

test_case 'fleet pane: stable request context identifies the editor above the chat' \
  test_fleet_pane_reads_from_the_request_origin
test_case 'fleet pane: implicit focus targets another editor and mock input changes its buffer' \
  test_fleet_pane_distinguishes_focus_and_mutating_input
