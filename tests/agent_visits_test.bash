#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention.bash"
. "$TESTS_DIR/lib/tmux_screen.bash"

assert_request_counts() {
  local unseen="$1" acknowledged="$2" i counts
  for ((i = 0; i < 100; i++)); do
    counts="$(attention_counts)"
    if [[ "$unseen" == 0 && "$counts" != *'󰹇 '* || "$counts" == *"fg=orange]󰹇 $unseen "* ]] &&
      [[ "$acknowledged" == 0 && "$counts" != *'… '* || "$counts" == *"fg=yellow]… $acknowledged "* ]]; then
      return
    fi
    sleep 0.02
  done
  fail "expected $unseen unseen and $acknowledged acknowledged requests, got [$counts]"
}

test_deliberate_pane_selection() {
  local first second
  command -v tmux >/dev/null || return 0
  prepare_attention
  first="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  second="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  attention_tmux select-pane -t "$second"
  assert_request_counts 2 0

  attention_tmux send-keys -K -c "$TEST_TMUX_CLIENT_NAME" C-k
  assert_request_counts 1 1
  attention_hook "$second" codex second PostToolUse
  assert_request_counts 1 0
}

test_case 'agent visits: keyboard reselect acknowledges just the chosen request' test_deliberate_pane_selection

test_watching_agent() {
  local pane
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  attention_tmux send-keys -K -c "$TEST_TMUX_CLIENT_NAME" C-k
  assert_eq "$pane" "$(attention_tmux list-clients -F '#{pane_id}')"
  attention_hook "$pane" codex first PermissionRequest
  assert_request_counts 0 1

  attention_hook "$pane" codex second SessionStart
  attention_hook "$pane" codex second PermissionRequest
  assert_request_counts 1 0
}

test_case 'agent visits: watching covers new requests until the agent changes' test_watching_agent

assert_client_view() {
  local session="$1" expected="$2" format="$3" i actual
  for ((i = 0; i < 100; i++)); do
    actual="$(attention_tmux list-clients -t "$session" -F "$format")"
    [[ "$expected" == "$actual" ]] && return 0
    sleep 0.02
  done
  fail "expected client on $expected, got [$actual]"
}

test_hover_click() {
  local first second
  command -v tmux >/dev/null || return 0
  prepare_attention
  first="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  second="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_hook "$second" codex first SessionStart
  attention_hook "$second" codex first PermissionRequest '{"request_id":"a"}'
  start_tmux_screen "$ATTENTION_SOCKET" desk 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  assert_client_view desk "$first" '#{pane_id}'

  tmux_screen send-keys -l $'\033[<35;80;8M'
  assert_client_view desk "$second" '#{pane_id}'
  assert_request_counts 1 0
  tmux_screen send-keys -l $'\033[<0;80;8M\033[<0;80;8m'
  assert_request_counts 0 1

  tmux_screen send-keys -l $'\033[<35;18;8M'
  assert_client_view desk "$first" '#{pane_id}'
  tmux_screen send-keys -l $'\033[<35;80;8M'
  assert_client_view desk "$second" '#{pane_id}'
  attention_hook "$second" codex first PermissionRequest '{"request_id":"b"}'
  assert_request_counts 1 0
}

test_case 'agent visits: click after hover acknowledges a request with focus-follows-mouse' test_hover_click

test_linked_viewing() {
  local pane focused
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first PermissionRequest '{"request_id":"a"}'
  attention_tmux select-pane -t "$pane"
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  start_tmux_screen "$ATTENTION_SOCKET" agents 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  assert_client_view agents "$pane" '#{pane_id}'
  TMUX="$ATTENTION_ADDRESS" "$HOME/.zfuns/taw-agent-status" sync
  assert_request_counts 1 0

  tmux_screen send-keys C-k
  assert_request_counts 0 1
  focused='#{m:*focused*,#{client_flags}}'
  tmux_screen send-keys -l $'\033[O'
  assert_client_view agents 0 "$focused"
  tmux_screen send-keys -l $'\033[I'
  assert_client_view agents 1 "$focused"
  attention_hook "$pane" codex first PermissionRequest '{"request_id":"b"}'
  assert_request_counts 1 0

  tmux_screen send-keys C-k
  assert_request_counts 0 1
  stop_tmux_screen
  assert_client_view agents '' '#{pane_id}'
  start_tmux_screen "$ATTENTION_SOCKET" agents 100 32
  assert_client_view agents "$pane" '#{pane_id}'
  assert_request_counts 0 1
  attention_hook "$pane" codex first PermissionRequest '{"request_id":"c"}'
  assert_request_counts 1 0

  attention_tmux send-keys -K -c "$TEST_TMUX_CLIENT_NAME" C-k
  assert_request_counts 0 1
  attention_tmux new-window -t desk 'sleep 120'
  attention_tmux select-window -t desk:1
  assert_client_view desk "$pane" '#{pane_id}'
  attention_hook "$pane" codex first PermissionRequest '{"request_id":"d"}'
  assert_request_counts 1 0
}

test_case 'agent visits: linked clients share requests and focus loss ends watching' test_linked_viewing

test_review_visits() {
  local pane i
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first Stop '{"turn_id":"a"}'
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  start_tmux_screen "$ATTENTION_SOCKET" agents 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  tmux_screen send-keys -l $'\033[<35;80;8M'
  assert_client_view agents "$pane" '#{pane_id}'
  assert_client_view desk "$pane" '#{pane_id}'
  [[ "$(attention_counts)" == *'󰚩 1 '* ]] || fail 'hover and attachment must preserve a review'

  tmux_screen send-keys C-k
  for ((i = 0; i < 100; i++)); do
    [[ -n "$(attention_counts)" ]] || break
    sleep 0.02
  done
  assert_eq '' "$(attention_counts)" 'an explicit visit in a linked client clears the review for both'

  attention_hook "$pane" codex first UserPromptSubmit '{"turn_id":"b"}'
  attention_hook "$pane" codex first Stop '{"turn_id":"b"}'
  assert_eq '' "$(attention_counts)" 'a watched turn needs no review'
  tmux_screen send-keys -l $'\033[O'
  assert_client_view agents 0 '#{m:*focused*,#{client_flags}}'
  attention_hook "$pane" codex first Stop '{"turn_id":"b"}'
  assert_eq '' "$(attention_counts)" 'redelivering a watched turn cannot revive it'
  attention_hook "$pane" codex first UserPromptSubmit '{"turn_id":"c"}'
  attention_hook "$pane" codex first Stop '{"turn_id":"c"}'
  [[ "$(attention_counts)" == *'󰚩 1 '* ]] || fail 'a background turn must still create a review'
}

test_case 'agent visits: linked clients clear reviews only on deliberate visits' test_review_visits

test_window_session_selection() {
  local pane window project client
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  window="$(attention_tmux new-window -dP -t desk -F '#{pane_id}' 'sleep 120')"
  project="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex desk PermissionRequest
  attention_hook "$window" codex work PermissionRequest
  attention_hook "$project" codex project PermissionRequest '{"request_id":"a"}'
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"
  if attention_tmux send-keys -K -c "$client" C-l; then
    fail 'selecting a missing pane should fail'
  fi
  attention_tmux switch-client -c "$client" -T prefix
  attention_tmux send-keys -K -c "$client" n
  assert_client_view desk "$window" '#{pane_id}'
  assert_request_counts 2 1

  attention_tmux send-keys -K -c "$client" C-M-down
  assert_client_view project "$project" '#{pane_id}'
  assert_request_counts 1 2
  attention_hook "$project" codex project PermissionRequest '{"request_id":"b"}'
  assert_request_counts 1 2
  attention_tmux send-keys -K -c "$client" C-Tab
  attention_tmux send-keys -K -c "$client" C-M-j
  assert_client_view desk "$pane" '#{pane_id}'
  assert_request_counts 0 3
}

test_case 'agent visits: prefix, session and window keys acknowledge successful selections' \
  test_window_session_selection

test_tab_click() {
  local first second row i column
  command -v tmux >/dev/null || return 0
  prepare_attention
  first="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  second="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_tmux select-pane -t "$second" -T question
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second PermissionRequest
  start_tmux_screen "$ATTENTION_SOCKET" desk 180 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  assert_client_view desk "$first" '#{pane_id}'

  for ((i = 0; i < 100; i++)); do
    row="$(tmux_screen capture-pane -p | tail -n 1)"
    [[ "$row" == *question* ]] && break
    sleep 0.02
  done
  [[ "$row" == *question* ]] || fail "missing pane tab in [$row]"
  row="${row%%question*}"
  column=$((${#row} + 4))
  tmux_screen send-keys -l "$(printf '\033[<0;%s;32M\033[<0;%s;32m' "$column" "$column")"
  assert_client_view desk "$second" '#{pane_id}' || { tmux_screen capture-pane -p | tail -n 2; return 1; }
  assert_request_counts 1 1
  attention_hook "$second" codex second PostToolUse
  assert_request_counts 1 0
}

test_case 'agent visits: clicking a pane tab acknowledges its request' test_tab_click

test_pane_chooser_visit() {
  local pane client
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"
  attention_tmux switch-client -c "$client" -T prefix
  attention_tmux send-keys -K -c "$client" q
  assert_request_counts 1 0
  attention_tmux send-keys -K -c "$client" 2
  assert_client_view desk "$pane" '#{pane_id}'
  assert_request_counts 0 1
}

test_case 'agent visits: pane chooser acknowledges only on selection' test_pane_chooser_visit

test_native_chooser_visit() {
  local desk first window session client
  command -v tmux >/dev/null || return 0
  prepare_attention
  desk="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  first="$(attention_tmux new-session -dP -s first -F '#{pane_id}' 'sleep 120')"
  window="$(attention_tmux new-window -dP -t first -n Omega -F '#{pane_id}' 'sleep 120')"
  session="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$window" codex window Stop
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  jump_to_agent "$client" first "$first"
  attention_tmux send-keys -K -c "$client" 'C-\' Tab Omegafirst Escape
  expect_client_pane "$client" first "$first"
  expect_attention_counts '#[fg=yellow]… 1 #[default]#[fg=green]󰚩 1 #[default]'
  return_to_origin "$client" desk "$desk"

  attention_tmux send-keys -K -c "$client" 'C-\' BTab first Enter
  expect_client_pane "$client" first "$first"
  attention_tmux send-keys -K -c "$client" 'C-\' Tab Omegafirst Enter
  expect_client_pane "$client" first "$window"
  expect_attention_counts '#[fg=yellow]… 1 #[default]'
  attention_hook "$session" codex session PermissionRequest
  attention_tmux send-keys -K -c "$client" 'C-\' BTab Atlas Enter
  expect_client_pane "$client" Atlas "$session"
  assert_request_counts 0 2
}

test_case 'agent visits: native window and session selectors visit only on acceptance' test_native_chooser_visit
