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

test_navigation_cycle() {
  local review question permission arrival client counts
  command -v tmux >/dev/null || return 0
  prepare_attention
  review="$(attention_tmux new-session -dP -s review -F '#{pane_id}' 'sleep 120')"
  question="$(attention_tmux new-session -dP -s question -F '#{pane_id}' 'sleep 120')"
  permission="$(attention_tmux new-session -dP -s permission -F '#{pane_id}' 'sleep 120')"
  arrival="$(attention_tmux new-session -dP -s arrival -F '#{pane_id}' 'sleep 120')"
  attention_hook "$review" codex review Stop
  attention_hook "$question" codex question PreToolUse '{"tool_name":"request_user_input"}'
  attention_hook "$permission" codex permission PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  jump_to_agent "$client" question "$question"
  jump_to_agent "$client" permission "$permission"
  attention_hook "$arrival" codex arrival PermissionRequest
  counts="$(attention_counts)"
  [[ "$counts" == *'󰹇 1 '*'… 2 '*'󰚩 1 '* ]] || fail "new arrivals must count immediately, got [$counts]"
  jump_to_agent "$client" review "$review"
  jump_to_agent "$client" arrival "$arrival"
  expect_attention_counts '#[fg=yellow]… 3 #[default]'
  jump_to_agent "$client" question "$question"
}

test_case 'agent navigation: a new request follows the pending review before the cycle restarts' \
  test_navigation_cycle

test_independent_navigation() {
  local first second third review failure left right i
  command -v tmux >/dev/null || return 0
  prepare_attention
  first="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  second="$(attention_tmux new-window -dP -t project -F '#{pane_id}' 'sleep 120')"
  third="$(attention_tmux new-window -dP -t project -F '#{pane_id}' 'sleep 120')"
  review="$(attention_tmux new-session -dP -s review -F '#{pane_id}' 'sleep 120')"
  failure="$(attention_tmux new-session -dP -s failure -F '#{pane_id}' 'sleep 120')"
  attention_hook "$failure" claude 46275780-9c0b-4ccc-9607-a291a3d43e52 StopFailure
  attention_hook "$review" codex review Stop
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second PermissionRequest
  attention_hook "$third" codex third PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  left="$TEST_TMUX_CLIENT_NAME"
  start_tmux_screen "$ATTENTION_SOCKET" desk 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  for ((i = 0; i < 100; i++)); do
    right="$(attention_tmux list-clients -f "#{!=:#{client_name},$left}" -F '#{client_name}')"
    [[ -z "$right" ]] || break
    sleep 0.02
  done
  [[ -n "$right" ]] || fail 'second client did not attach'

  jump_to_agent "$left" project "$first"
  jump_to_agent "$right" project "$second"
  attention_tmux send-keys -K -c "$left" C-M-l
  expect_attention_counts '#[fg=yellow]… 3 #[default]#[fg=green]󰚩 2 #[default]'
  jump_to_agent "$left" project "$second"
  jump_to_agent "$left" failure "$failure"
  jump_to_agent "$right" project "$third"
  jump_to_agent "$right" project "$first"
  jump_to_agent "$right" review "$review"
  expect_attention_counts '#[fg=yellow]… 3 #[default]'
  jump_to_agent "$left" project "$first"
}

test_case 'agent navigation: clients share visits while keeping independent cycles' \
  test_independent_navigation
