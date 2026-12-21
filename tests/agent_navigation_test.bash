#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention.bash"
. "$TESTS_DIR/lib/tmux_screen.bash"

expect_navigation_message() {
  local message="$1" i screen
  for ((i = 0; i < 100; i++)); do
    screen="$(tmux_screen capture-pane -p)"
    [[ "$screen" == *"$message"* ]] && return
    sleep 0.02
  done
  fail "expected message [$message], got [$screen]"
}

test_empty_queue() {
  local origin
  command -v tmux >/dev/null || return 0
  prepare_attention
  origin="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  start_tmux_screen "$ATTENTION_SOCKET" desk 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  tmux_screen send-keys C-M-f
  expect_navigation_message 'No agents need attention'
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
  local desk first second third shell review failure left right
  command -v tmux >/dev/null || return 0
  prepare_attention
  desk="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  first="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  second="$(attention_tmux new-window -dP -t project -F '#{pane_id}' 'sleep 120')"
  third="$(attention_tmux new-window -dP -t project -F '#{pane_id}' 'sleep 120')"
  shell="$(attention_tmux split-window -dhP -t "$second" -F '#{pane_id}' 'sleep 120')"
  review="$(attention_tmux new-session -dP -s review -F '#{pane_id}' 'sleep 120')"
  failure="$(attention_tmux new-session -dP -s failure -F '#{pane_id}' 'sleep 120')"
  attention_hook "$failure" claude 46275780-9c0b-4ccc-9607-a291a3d43e52 StopFailure
  attention_hook "$review" codex review Stop
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second PermissionRequest
  attention_hook "$third" codex third PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  left="$TEST_TMUX_CLIENT_NAME"
  start_attention_peer
  right="$ATTENTION_PEER"

  jump_to_agent "$left" project "$first"
  jump_to_agent "$right" project "$second"
  attention_tmux send-keys -K -c "$left" C-M-l
  expect_attention_counts '#[fg=yellow]… 3 #[default]#[fg=green]󰚩 2 #[default]'
  jump_to_agent "$left" project "$second"
  attention_tmux send-keys -K -c "$left" C-k
  expect_client_pane "$left" project "$shell"
  jump_to_agent "$left" failure "$failure"
  jump_to_agent "$right" project "$third"
  jump_to_agent "$right" project "$first"
  jump_to_agent "$right" review "$review"
  expect_attention_counts '#[fg=yellow]… 3 #[default]'
  jump_to_agent "$left" project "$first"
  return_to_origin "$left" project "$shell"
  return_to_origin "$right" desk "$desk"
}

test_case 'agent navigation: clients share visits with independent cycles and manual departures' \
  test_independent_navigation

test_return_after_multiple_jumps() {
  local origin other first second client
  command -v tmux >/dev/null || return 0
  prepare_attention
  origin="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  other="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  first="$(attention_tmux new-session -dP -s first -F '#{pane_id}' 'sleep 120')"
  second="$(attention_tmux new-session -dP -s second -F '#{pane_id}' 'sleep 120')"
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second Stop
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  jump_to_agent "$client" first "$first"
  attention_tmux select-pane -t "$other"
  attention_tmux new-window -t desk 'sleep 120'
  jump_to_agent "$client" second "$second"
  return_to_origin "$client" desk "$origin"
}

test_case 'agent navigation: return restores the first pane after multiple jumps' \
  test_return_after_multiple_jumps

test_return_after_manual_creation() {
  local agent client key created
  command -v tmux >/dev/null || return 0
  prepare_attention
  attention_tmux set-option -g default-command 'sleep 120'
  agent="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  attention_hook "$agent" codex project PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  for key in c -; do
    jump_to_agent "$client" project "$agent"
    attention_tmux send-keys -K -c "$client" 'C-\' "$key"
    created="$(attention_tmux list-clients -F '#{pane_id}')"
    [[ "$created" != "$agent" ]] || fail "Prefix $key did not create a foreground pane"
    jump_to_agent "$client" project "$agent"
    return_to_origin "$client" project "$created"
  done
}

test_case 'agent navigation: a new foreground window or split starts a fresh excursion' \
  test_return_after_manual_creation

test_return_after_pane_or_window_closes() {
  local origin other window agent client
  command -v tmux >/dev/null || return 0
  prepare_attention
  origin="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  other="$(attention_tmux split-window -dhP -t desk -F '#{pane_id}' 'sleep 120')"
  agent="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  attention_hook "$agent" codex project PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  jump_to_agent "$client" project "$agent"
  attention_tmux kill-pane -t "$origin"
  window="$(attention_tmux new-window -P -t desk -F '#{pane_id}' 'sleep 120')"
  return_to_origin "$client" desk "$other"

  jump_to_agent "$client" project "$agent"
  attention_tmux link-window -d -s desk:1 -t project:
  attention_tmux unlink-window -t desk:1
  return_to_origin "$client" desk "$window"
}

test_case 'agent navigation: return prefers the original window then the session after closures' \
  test_return_after_pane_or_window_closes

test_return_after_session_closes() {
  local agent other client
  command -v tmux >/dev/null || return 0
  prepare_attention
  agent="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  other="$(attention_tmux split-window -dhP -t project -F '#{pane_id}' 'sleep 120')"
  attention_hook "$agent" codex project PermissionRequest
  start_tmux_screen "$ATTENTION_SOCKET" desk 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  tmux_screen send-keys C-M-f
  expect_attention_counts '#[fg=yellow]… 1 #[default]'
  client="$(attention_tmux list-clients -F '#{client_name}')"
  attention_tmux new-session -d -s dashboard 'sleep 120'
  attention_tmux set-option -t dashboard @taw_agent_dashboard_session 1
  attention_tmux link-window -s project:1 -t dashboard:
  tmux_screen send-keys -l $'\033[O\033[I'
  tmux_screen send-keys -l $'\033[<0;18;8M\033[<0;18;8m'
  tmux_screen send-keys -l $'\033[<35;80;8M'
  expect_client_pane "$client" project "$other"

  attention_tmux link-window -d -s desk:1 -t project:
  attention_tmux kill-session -t desk
  attention_tmux new-session -d -s desk 'sleep 120'
  tmux_screen send-keys C-M-b
  expect_navigation_message 'Original session closed'
  assert_eq "$other" "$(attention_tmux list-clients -F '#{pane_id}')" 'return stays put'
}

test_case 'agent navigation: return explains a closed session and ignores a replacement by name' \
  test_return_after_session_closes

test_return_after_taw_selection() {
  local desk agent manual client peer i
  command -v tmux >/dev/null && command -v fzf >/dev/null && command -v zsh >/dev/null || return 0
  prepare_attention
  desk="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  agent="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  manual="$(attention_tmux new-session -dP -s manual -F '#{pane_id}' 'sleep 120')"
  attention_hook "$agent" codex project PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  peer="$TEST_TMUX_CLIENT_NAME"
  start_tmux_screen "$ATTENTION_SOCKET" desk 150 36
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  tmux_screen send-keys C-M-f
  expect_attention_counts '#[fg=yellow]… 1 #[default]'
  client="$(attention_tmux list-clients -t project -F '#{client_name}')"

  tmux_screen send-keys C-f
  expect_navigation_message 'manual'
  tmux_screen send-keys Escape
  for ((i = 0; i < 100; i++)); do
    [[ "$(tmux_screen capture-pane -p)" == *' taw '* ]] || break
    sleep 0.02
  done
  return_to_origin "$client" desk "$desk"

  jump_to_agent "$client" project "$agent"
  tmux_screen send-keys C-f
  expect_navigation_message 'manual'
  jump_to_agent "$peer" project "$agent"
  attention_hook "$manual" codex manual Stop
  tmux_screen send-keys manual
  expect_navigation_message 'session> manual'
  tmux_screen send-keys Enter
  expect_client_pane "$client" manual "$manual"
  expect_attention_counts '#[fg=yellow]… 1 #[default]'
  attention_hook "$manual" codex manual PermissionRequest
  expect_attention_counts '#[fg=yellow]… 2 #[default]'
  return_to_origin "$peer" desk "$desk"
  jump_to_agent "$client" project "$agent"
  return_to_origin "$client" manual "$manual"
}

test_case 'agent navigation: a taw session selection establishes a fresh return destination' \
  test_return_after_taw_selection
