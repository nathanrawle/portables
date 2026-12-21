#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention.bash"
. "$TESTS_DIR/lib/tmux_screen.bash"

prepare_status_tabs() {
  mkdir -p "$TEST_TMPDIR/home/project"
  cd "$TEST_TMPDIR/home/project"
  git init -q -b "${2:-work}"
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

test_narrow_window_tabs() {
  local window_row pane_row pane
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 101
  wait_for_status_rows ' ^ code *   k docs ' 'project on  work'
  assert_eq ' ^ code *   k docs   ' "${window_row:40:21}" "window tabs shifted in [$window_row]"
  assert_eq ' > edit   k test ' "${pane_row:42:17}" "pane tabs shifted in [$pane_row]"

  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s other 'sleep 120')"
  attention_hook "$pane" codex first PermissionRequest '{"turn_id":"one"}'
  wait_for_status_rows '󰹇 1' 'project on  work'
  assert_eq ' ^ code *   k docs   ' "${window_row:40:21}" "request shifted tabs in [$window_row]"

  tmux_screen send-keys -l $'\034'
  wait_for_status_rows '..  desk:1.1' 'project on  work'
  [[ "$window_row" == '󰹇 1 '*'^ code *   k docs '*'(C-\)->...  desk:1.1'* ]] ||
    fail "prefix, tabs or session lost in [$window_row]"
}

test_case 'tmux status: narrow tabs make room for the prefix without clipping it' test_narrow_window_tabs

test_narrow_pane_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 101 feature/detailed-status-check
  wait_for_status_rows ' ^ code *   k docs ' 'project on  feature/detailed-status-check'
  [[ "$pane_row" == *' > edit   k test '*'pwd='*'project on  feature/detailed-status-check'* ]] ||
    fail "tabs, path or branch lost in [$pane_row]"
}

test_case 'tmux status: narrow pane tabs leave room for the path and branch' test_narrow_pane_tabs

test_cramped_window_tabs() {
  local window_row pane_row pane
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 45
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s other 'sleep 120')"
  attention_hook "$pane" codex first PermissionRequest '{"turn_id":"one"}'
  attention_tmux rename-session -t desk client-with-a-longer-name
  wait_for_status_rows 'name' 'project on  work'
  [[ "$window_row" == '󰹇 1 '*'^ code *'*'client-with-a-'* ]] ||
    fail "lost the request, active tab or session in [$window_row]"
}

test_case 'tmux status: keep the active window accessible on cramped terminals' test_cramped_window_tabs

test_cramped_pane_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 45 feature/detailed-status-check
  attention_tmux select-pane -t desk:code.2
  wait_for_status_rows 'desk:1.2' 'project on  feature'
  [[ "$pane_row" == *' > test '*'pwd='*'project on  feature'* ]] ||
    fail "lost the active pane, path or branch in [$pane_row]"
}

test_case 'tmux status: keep the selected pane accessible on cramped terminals' test_cramped_pane_tabs
