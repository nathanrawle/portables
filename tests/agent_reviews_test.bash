#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention.bash"

test_requests_and_review() {
  local permission question reply counts
  command -v tmux >/dev/null || return 0
  prepare_attention
  permission="$(attention_tmux new-session -dP -s first -F '#{pane_id}' 'sleep 120')"
  question="$(attention_tmux new-session -dP -s second -F '#{pane_id}' 'sleep 120')"
  reply="$(attention_tmux new-session -dP -s third -F '#{pane_id}' 'sleep 120')"
  attention_hook "$permission" codex first PermissionRequest '{"turn_id":"a"}'
  attention_hook "$question" claude 46275780-9c0b-4ccc-9607-a291a3d43e52 PreToolUse \
    '{"tool_name":"AskUserQuestion","tool_use_id":"q1"}'
  attention_hook "$reply" codex third SessionStart
  attention_hook "$reply" codex third Stop '{"turn_id":"b","last_assistant_message":"OK"}'
  counts="$(attention_counts)"
  [[ "$counts" == *'fg=orange]󰹇 2 '*'fg=green]󰚩 1 '* && "$counts" != *'… '* ]] \
    || fail "expected two requests and one review across linked sessions, got [$counts]"
}

test_case 'agent reviews: two requests and one short answer' test_requests_and_review

test_claude_reviews() {
  local question failure first second counts
  command -v tmux >/dev/null || return 0
  prepare_attention
  question="$(attention_tmux new-session -dP -s first -F '#{pane_id}' 'sleep 120')"
  failure="$(attention_tmux new-session -dP -s second -F '#{pane_id}' 'sleep 120')"
  first=46275780-9c0b-4ccc-9607-a291a3d43e52
  second=2ccad637-29f5-461d-85ec-60868a74963f
  attention_hook "$question" claude "$first" SessionStart
  attention_hook "$failure" claude "$second" SessionStart
  attention_hook "$failure" claude "$second" PostToolUseFailure '{"is_interrupt":false}'
  attention_hook "$question" claude "$first" PostToolUseFailure '{"is_interrupt":true}'
  assert_eq '' "$(attention_counts)" 'interruptions and tool failures do not finish turns'
  attention_hook "$question" claude "$first" Stop
  assert_eq '' "$(attention_counts)" 'a delayed stop without a turn ID cannot revive an interruption'

  attention_hook "$question" claude "$first" UserPromptSubmit
  attention_hook "$question" claude "$first" Stop '{"last_assistant_message":"Shall I continue?"}'
  attention_hook "$failure" claude "$second" StopFailure '{"error":"rate_limit"}'
  counts="$(attention_counts)"
  [[ "$counts" == *'fg=green]󰚩 2 '* && "$counts" != *'󰹇 '* && "$counts" != *'… '* ]] \
    || fail "expected a plain-text question and a failed turn in reviews, got [$counts]"
  attention_hook "$question" claude "$first" UserPromptSubmit
  [[ "$(attention_counts)" == *'󰚩 1 '* ]] || fail 'a new prompt should leave just the failed turn'
  attention_hook "$failure" claude "$second" SessionEnd
  assert_eq '' "$(attention_counts)" 'exit clears the failed turn'
}

test_case 'agent reviews: Claude prose questions and failed turns share one count' test_claude_reviews

test_late_reviews() {
  local pane
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first UserPromptSubmit '{"turn_id":"a"}'
  attention_hook "$pane" codex first Interrupt '{"turn_id":"a"}'
  attention_hook "$pane" codex first Stop '{"turn_id":"a"}'
  assert_eq '' "$(attention_counts)" 'a delayed stop cannot turn an interruption into a review'
  attention_hook "$pane" codex first UserPromptSubmit '{"turn_id":"b"}'
  attention_hook "$pane" codex first Stop '{"turn_id":"a"}'
  assert_eq '' "$(attention_counts)" 'a delayed stop must leave the current turn alone'
  attention_hook "$pane" codex first Stop '{"turn_id":"b"}'
  [[ "$(attention_counts)" == *'󰚩 1 '* ]] || fail 'the current turn can still finish'
  attention_hook "$pane" codex first PostToolUse '{"turn_id":"b","tool_use_id":"tool"}'
  assert_eq '' "$(attention_counts)" 'resuming work supersedes the review'
}

test_case 'agent reviews: delayed stops cannot revive interrupted turns' test_late_reviews
