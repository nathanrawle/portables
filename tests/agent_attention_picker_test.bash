#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention_picker.bash"

test_empty_attention_picker() {
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  start_attention_client
  open_attention_picker
  tmux_screen send-keys Enter K Z U
  expect_picker 'attention> KZU'
  tmux_screen send-keys Escape
  expect_picker_closed
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'Escape must leave the client in place'
}

test_case 'attention picker: empty queue remains open for search and cancellation' test_empty_attention_picker

test_attention_picker_search() {
  local repo pane project other
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  export TAW_ICONS=unicode
  prepare_attention
  repo="$TEST_TMPDIR/checkout with spaces"
  git init -q -b feat/KZU "$repo"
  other="$(attention_tmux new-session -dP -s other -F '#{pane_id}' 'sleep 120')"
  attention_hook "$other" codex other PermissionRequest
  project="$(attention_tmux new-session -dP -s Atlas -c "$repo" -F '#{session_id}' 'sleep 120')"
  pane="$(attention_tmux display-message -p -t Atlas '#{pane_id}')"
  attention_tmux link-window -d -s Atlas: -t desk:
  ATTENTION_ADDRESS="${ATTENTION_ADDRESS%,*},${project#\$}" attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first PreToolUse '{"tool_name":"request_user_input"}'
  start_attention_client
  open_attention_picker
  expect_picker '◉ +Atlas +feat/KZU +Codex +question +[0-9]+s'
  tmux_screen send-keys -l 'Atlas KZU Codex question'
  expect_picker '1/2'
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'search must stay in place'
  [[ "$(attention_counts)" == *'󰹇 2'* ]] || fail 'highlighting must leave both requests unseen'
  tmux_screen send-keys Enter
  expect_picker_closed
  assert_eq "Atlas:$pane" "$(attention_tmux list-clients -F '#{session_name}:#{pane_id}')" \
    'the filtered result should open in the original project'
  [[ "$(attention_counts)" == *'󰹇 1 '*'… 1 '* ]] || fail 'only the selected request should be acknowledged'
}

test_case 'attention picker: search project, branch, agent and request then visit' test_attention_picker_search

test_attention_picker_review() {
  local review request
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  export TAW_ICONS=nerd
  prepare_attention
  review="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  request="$(attention_tmux new-session -dP -s Beacon -F '#{pane_id}' 'sleep 120')"
  attention_hook "$review" claude 46275780-9c0b-4ccc-9607-a291a3d43e52 StopFailure
  attention_hook "$request" codex second PermissionRequest
  start_attention_client
  open_attention_picker
  expect_picker '󰹇 +Beacon .*Codex +permission'
  expect_picker '󰚩 +Atlas .*Claude +review ✘'
  tmux_screen send-keys Down Up Down Enter
  expect_picker_closed
  assert_eq "$review" "$(attention_tmux list-clients -F '#{pane_id}')" 'reviews should follow requests'
  [[ "$(attention_counts)" == '#[fg=orange]󰹇 1 #[default]' ]] || fail 'a visit must clear only the review'
}

test_case 'attention picker: arrows select a failed review after requests' test_attention_picker_review
