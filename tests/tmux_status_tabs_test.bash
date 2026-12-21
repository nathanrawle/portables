#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention.bash"
. "$TESTS_DIR/lib/tmux_screen.bash"

prepare_status_tabs() {
  mkdir -p "$TEST_TMPDIR/home/project"
  cd "$TEST_TMPDIR/home/project"
  git init -q -b work
  prepare_attention
  attention_tmux rename-window -t desk code
  attention_tmux new-window -d -t desk -n docs 'sleep 120'
  attention_tmux select-pane -t desk:code -T edit
  attention_tmux split-window -d -t desk:code 'sleep 120'
  attention_tmux select-pane -t desk:code.2 -T test
  start_tmux_screen "$ATTENTION_SOCKET" desk "$1"
  trap 'stop_tmux_screen; cleanup_attention' EXIT
}

wait_for_status_rows() {
  local i rows
  for ((i = 0; i < 100; i++)); do
    rows="$(tmux_screen capture-pane -p | tail -n 2)"
    window_row="${rows%%$'\n'*}"
    pane_row="${rows#*$'\n'}"
    [[ "$window_row" == *"$1"* && "$pane_row" == *"$2"* ]] && return 0
    sleep 0.05
  done
  fail "expected [$1] and [$2] on status rows, got [$rows]"
}

test_centred_window_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 181
  wait_for_status_rows ' ^ code *   k docs ' 'on  work'
  assert_eq ' ^ code *   k docs   ' "${window_row:80:21}" "window tabs shifted in [$window_row]"
}

test_case 'tmux status: window tabs centre across the full terminal' test_centred_window_tabs

test_centred_pane_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 181
  wait_for_status_rows 'desk:1.1' 'project on  work'
  assert_eq ' > edit   k test ' "${pane_row:82:17}" "pane tabs shifted in [$pane_row]"
}

test_case 'tmux status: pane tabs centre with an asymmetric path and branch' test_centred_pane_tabs
