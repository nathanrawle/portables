#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention_picker.bash"

test_defer_current_request() {
  local request review client
  command -v tmux >/dev/null || return 0
  prepare_attention
  request="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  review="$(attention_tmux new-session -dP -s review -F '#{pane_id}' 'sleep 120')"
  attention_hook "$request" codex request PermissionRequest
  attention_hook "$review" codex review Stop
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  attention_tmux send-keys -K -c "$client" 'C-\' Z C-M-f
  expect_client_pane "$client" review "$review"
  expect_attention_counts '#[fg=orange]󰹇 1 #[default]'
  jump_to_agent "$client" desk "$request"
}

test_case 'agent deferral: Prefix Z postpones an unseen request until after a review' test_defer_current_request

test_defer_after_visit() {
  local first second review client
  command -v tmux >/dev/null || return 0
  prepare_attention
  first="$(attention_tmux new-session -dP -s first -F '#{pane_id}' 'sleep 120')"
  second="$(attention_tmux new-session -dP -s second -F '#{pane_id}' 'sleep 120')"
  review="$(attention_tmux new-session -dP -s review -F '#{pane_id}' 'sleep 120')"
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second PermissionRequest
  attention_hook "$review" codex review Stop
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  jump_to_agent "$client" first "$first"
  jump_to_agent "$client" second "$second"
  attention_tmux send-keys -K -c "$client" 'C-\' Z
  jump_to_agent "$client" review "$review"
  jump_to_agent "$client" first "$first"
  jump_to_agent "$client" second "$second"
}

test_case 'agent deferral: a visit before deferral cannot release the deferred item' test_defer_after_visit

test_defer_after_exit() {
  local request shell review arrival client
  command -v tmux >/dev/null || return 0
  prepare_attention
  request="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  shell="$(attention_tmux new-window -dP -t desk -F '#{pane_id}' 'sleep 120')"
  review="$(attention_tmux new-session -dP -s review -F '#{pane_id}' 'sleep 120')"
  arrival="$(attention_tmux new-session -dP -s arrival -F '#{pane_id}' 'sleep 120')"
  attention_hook "$request" codex request PermissionRequest
  attention_hook "$review" codex review Stop
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"

  attention_tmux send-keys -K -c "$client" 'C-\' Z 'C-\' n
  expect_client_pane "$client" desk "$shell"
  attention_tmux kill-pane -t "$review"
  attention_hook "$arrival" codex arrival Stop
  jump_to_agent "$client" desk "$request"
}

test_case 'agent deferral: a later review cannot prolong a deferral after the other agent exits' \
  test_defer_after_exit

test_shared_deferral() {
  local first second review left right desk
  command -v tmux >/dev/null || return 0
  prepare_attention
  desk="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  first="$(attention_tmux new-session -dP -s first -F '#{pane_id}' 'sleep 120')"
  second="$(attention_tmux new-session -dP -s second -F '#{pane_id}' 'sleep 120')"
  review="$(attention_tmux new-session -dP -s review -F '#{pane_id}' 'sleep 120')"
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second PermissionRequest
  attention_hook "$review" codex review Stop
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  left="$TEST_TMUX_CLIENT_NAME"
  start_attention_peer
  right="$ATTENTION_PEER"

  jump_to_agent "$left" first "$first"
  jump_to_agent "$right" second "$second"
  attention_tmux send-keys -K -c "$left" 'C-\' Z C-M-f
  expect_client_pane "$left" second "$second"
  jump_to_agent "$right" review "$review"
  jump_to_agent "$left" first "$first"
  jump_to_agent "$right" first "$first"
  return_to_origin "$right" desk "$desk"
  jump_to_agent "$right" first "$first"
}

test_case 'agent deferral: clients share a deferral but retain independent progress' test_shared_deferral

test_defer_lone_request() {
  local request shell client
  command -v tmux >/dev/null || return 0
  prepare_attention
  request="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  shell="$(attention_tmux new-window -dP -t desk -F '#{pane_id}' 'sleep 120')"
  attention_hook "$request" codex request PermissionRequest
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  client="$TEST_TMUX_CLIENT_NAME"
  attention_tmux send-keys -K -c "$client" 'C-\' Z 'C-\' n
  expect_client_pane "$client" desk "$shell"
  expect_attention_counts '#[fg=orange]󰹇 1 #[default]'
  jump_to_agent "$client" desk "$request"
}

test_case 'agent deferral: a lone request is still reachable' test_defer_lone_request

test_defer_highlighted_request() {
  local request review other
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  request="$(attention_tmux new-session -dP -s Zulu -F '#{pane_id}' 'sleep 120')"
  review="$(attention_tmux new-session -dP -s Zebra -F '#{pane_id}' 'sleep 120')"
  other="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  attention_hook "$other" codex other PermissionRequest
  attention_hook "$request" codex request PermissionRequest
  attention_hook "$review" codex review Stop
  start_attention_client
  open_attention_picker
  tmux_screen send-keys Z
  expect_picker '2/3'
  expect_picker 'Zulu .*permission.*Zebra .*review'
  tmux_screen send-keys C-z
  expect_picker 'Zebra .*review.*Zulu .*permission'
  expect_picker 'attention> Z'
  expect_attention_counts '#[fg=orange]󰹇 2 #[default]#[fg=green]󰚩 1 #[default]'
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'deferral must leave the client in place'
  tmux_screen send-keys Enter
  expect_picker_closed
  assert_eq Zulu "$(attention_tmux list-clients -F '#{session_name}')" 'the same agent should remain highlighted'
}

test_case 'agent deferral: Ctrl+Z keeps uppercase search and the highlighted agent in the popup' \
  test_defer_highlighted_request

test_stale_picker_deferral() {
  local request review
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  delay_picker_key ctrl-z
  prepare_attention
  request="$(attention_tmux new-session -dP -s Zulu -F '#{pane_id}' 'sleep 120')"
  review="$(attention_tmux new-session -dP -s Zebra -F '#{pane_id}' 'sleep 120')"
  attention_hook "$request" codex request PreToolUse '{"tool_name":"request_user_input"}'
  attention_hook "$review" codex review Stop
  start_attention_client
  open_attention_picker
  tmux_screen send-keys Z
  expect_picker 'attention> Z'
  expect_picker 'Zulu .*question.*Zebra .*review'
  tmux_screen send-keys C-z
  expect_pending_picker_key
  attention_hook "$request" codex request PermissionRequest
  attention_tmux wait-for -S deliver
  expect_picker 'Zulu .*permission.*Zebra .*review'
  expect_picker 'attention> Z'
  tmux_screen send-keys Escape
  expect_picker_closed
  jump_to_agent "$(attention_tmux list-clients -F '#{client_name}')" Zulu "$request"
}

test_case 'agent deferral: pending Ctrl+Z skips a replacement while filtering' test_stale_picker_deferral
