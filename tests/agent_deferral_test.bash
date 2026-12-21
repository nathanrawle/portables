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
