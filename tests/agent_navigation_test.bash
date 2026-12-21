#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention.bash"
. "$TESTS_DIR/lib/tmux_screen.bash"

jump_to_agent() {
  local client="$1" session="$2" pane="$3" actual i
  attention_tmux send-keys -K -c "$client" C-M-f
  for ((i = 0; i < 100; i++)); do
    actual="$(attention_tmux list-clients -f "#{==:#{client_name},$client}" -F '#{session_name}:#{pane_id}')"
    [[ "$actual" == "$session:$pane" ]] && return
    sleep 0.02
  done
  fail "expected $client to jump to $session:$pane, got [$actual]"
}

expect_attention_counts() {
  local expected="$1" counts i
  for ((i = 0; i < 100; i++)); do
    counts="$(attention_counts)"
    [[ "$counts" == "$expected" ]] && return
    sleep 0.02
  done
  fail "expected counts [$expected], got [$counts]"
}

test_empty_queue() {
  local origin i screen
  command -v tmux >/dev/null || return 0
  prepare_attention
  origin="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  start_tmux_screen "$ATTENTION_SOCKET" desk 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  tmux_screen send-keys C-M-f
  for ((i = 0; i < 100; i++)); do
    screen="$(tmux_screen capture-pane -p)"
    [[ "$screen" != *'No agents need attention'* ]] || break
    sleep 0.02
  done
  [[ "$screen" == *'No agents need attention'* ]] || fail "expected empty queue message, got [$screen]"
  assert_eq "$origin" "$(attention_tmux list-clients -F '#{pane_id}')" 'empty queue stays in place'
}

test_case 'agent navigation: empty queue leaves the client in place with a message' test_empty_queue

test_project_jump() {
  local pane
  command -v tmux >/dev/null || return 0
  prepare_attention
  attention_tmux new-session -d -s project 'sleep 120'
  pane="$(attention_tmux split-window -dhP -t project -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  jump_to_agent "$TEST_TMUX_CLIENT_NAME" project "$pane"
  expect_attention_counts '#[fg=yellow]… 1 #[default]'

  attention_hook "$pane" codex first UserPromptSubmit
  attention_hook "$pane" codex first Stop
  assert_eq '' "$(attention_counts)" 'a jump establishes active viewing'
}

test_case 'agent navigation: a jump visits the project pane and starts watching' test_project_jump

test_original_project_and_fallback() {
  local pane project client
  command -v tmux >/dev/null || return 0
  prepare_attention
  project="$(attention_tmux new-session -dP -s project -F '#{session_id}' 'sleep 120')"
  pane="$(attention_tmux display-message -p -t project '#{pane_id}')"
  attention_tmux link-window -d -s project: -t desk:
  ATTENTION_ADDRESS="${ATTENTION_ADDRESS%,*},${project#\$}" attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"
  jump_to_agent "$client" project "$pane"
  expect_attention_counts '#[fg=yellow]… 1 #[default]'

  attention_tmux switch-client -c "$client" -t desk:1
  attention_tmux unlink-window -t project:1
  jump_to_agent "$client" desk "$pane"
}

test_case 'agent navigation: prefer the original project then another ordinary link' \
  test_original_project_and_fallback
