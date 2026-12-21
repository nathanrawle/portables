#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention_picker.bash"

test_dismiss_current_request() {
  local pane question
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  question='{"tool_name":"request_user_input","tool_use_id":"first","tool_input":{"question":"Proceed?"}}'
  attention_hook "$pane" codex agent PreToolUse "$question"
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  start_attention_client
  expect_picker 'desk:'
  tmux_screen send-keys C-M-f
  expect_picker '… 1'
  tmux_screen send-keys 'C-\' K
  expect_picker 'Dismissed.*Ctrl\+U'
  assert_eq 'desk:' "$(attention_tmux list-clients -f "#{==:#{client_name},$TEST_TMUX_CLIENT_NAME}" \
    -F '#{session_name}:#{E:@taw_outstanding}')" 'the other client should also see an empty queue'
  attention_hook "$pane" codex agent PreToolUse "$question"
  assert_eq '' "$(attention_counts)" 'a duplicate question must stay dismissed'
  open_attention_picker
  expect_picker 'Atlas .*dismissed'
  tmux_screen send-keys C-u
  expect_picker '… Atlas .*question'
  assert_eq '#[fg=yellow]… 1 #[default]' "$(attention_counts)" 'undo preserves acknowledgement'
  tmux_screen send-keys C-k
  expect_picker 'Atlas .*dismissed'
  attention_hook "$pane" codex agent PreToolUse "${question/first/second}"
  expect_picker 'Atlas .*question'
}

test_case 'agent dismissal: Prefix K dismisses one request across clients' test_dismiss_current_request

test_undo_dismissals() {
  local first second i
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  first="$(attention_tmux new-session -dP -s KU-Atlas -F '#{pane_id}' 'sleep 120')"
  second="$(attention_tmux new-session -dP -s KU-Beacon -F '#{pane_id}' 'sleep 120')"
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second Stop
  start_attention_client
  open_attention_picker
  tmux_screen send-keys K U
  expect_picker 'attention> KU'
  expect_picker '2/2'
  tmux_screen send-keys Down C-k
  expect_picker 'Dismissed.*Ctrl\+U'
  expect_picker 'KU-Beacon .*idle'
  expect_picker 'KU-Atlas .*permission'
  expect_picker 'attention> KU'
  assert_eq '#[fg=orange]󰹇 1 #[default]' "$(attention_counts)" 'dismiss only the highlighted review'
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'dismissing stays in place'
  for ((i = 0; i < 80; i++)); do
    [[ "$(tmux_screen capture-pane -p)" == *'Dismissed'* ]] || break
    sleep 0.05
  done
  [[ "$i" -lt 80 ]] || fail 'the undo hint should disappear'
  tmux_screen send-keys Up C-k
  expect_picker 'KU-Atlas .*dismissed'
  tmux_screen send-keys Escape
  expect_picker_closed
  open_attention_picker
  expect_picker 'KU-Atlas .*dismissed'
  tmux_screen send-keys K U C-u
  expect_picker 'KU-Beacon .*idle'
  expect_picker 'KU-Atlas .*permission'
  expect_picker 'attention> KU'
  tmux_screen send-keys C-u
  expect_picker '2/2'
  expect_picker 'KU-Beacon .*review'
  expect_picker 'attention> KU'
  [[ "$(attention_counts)" == *'󰹇 1 '*'󰚩 1 '* ]] || fail 'restore both counts'
}

test_case 'agent dismissal: Ctrl+U reverses successive Ctrl+K actions after reopening a cleared queue' test_undo_dismissals

test_skip_obsolete_dismissals() {
  local name pane replaced resumed exited remaining
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  for name in Kept Replaced Resumed Exited; do
    pane="$(attention_tmux new-session -dP -s "$name" -F '#{pane_id}' 'sleep 120')"
    attention_hook "$pane" codex "$name" PermissionRequest
  done
  start_attention_client
  open_attention_picker
  tmux_screen send-keys -l permission
  expect_picker '4/4'
  for remaining in 3 2 1 0; do
    tmux_screen send-keys C-k
    expect_picker " $remaining/4 "
  done
  tmux_screen send-keys C-w
  replaced="$(attention_tmux display-message -p -t Replaced '#{pane_id}')"
  resumed="$(attention_tmux display-message -p -t Resumed '#{pane_id}')"
  exited="$(attention_tmux display-message -p -t Exited '#{pane_id}')"
  attention_hook "$replaced" codex Replaced Stop
  attention_hook "$resumed" codex Resumed UserPromptSubmit
  attention_hook "$exited" codex Exited SessionEnd
  expect_picker 'Replaced .*review'
  tmux_screen send-keys C-u
  expect_picker 'Kept .*permission'
  expect_picker '3/3'
  [[ "$(attention_counts)" == *'󰹇 1 '*'󰚩 1 '* ]] || fail 'restore only the outstanding request'
}

test_case 'agent dismissal: undo skips replacements, resumed work and exits' test_skip_obsolete_dismissals

test_cancel_stale_dismissal() {
  local pane question
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  delay_picker_key ctrl-k
  prepare_attention
  pane="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  question='{"tool_name":"request_user_input","tool_use_id":"one"}'
  attention_hook "$pane" codex first PreToolUse "$question"
  start_attention_client
  open_attention_picker
  expect_picker 'Atlas .*question'
  tmux_screen send-keys C-k
  expect_pending_picker_key
  attention_hook "$pane" codex first PreToolUse "${question/one/two}"
  attention_tmux wait-for -S deliver
  tmux_screen send-keys A
  expect_picker 'attention> A'
  assert_eq '#[fg=orange]󰹇 1 #[default]' "$(attention_counts)" 'the replacement must remain unseen'
}

test_case 'agent dismissal: a pending Ctrl+K cannot dismiss a replacement' test_cancel_stale_dismissal
