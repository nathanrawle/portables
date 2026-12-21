#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention.bash"

test_permission_request_count() {
  local pane count
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  assert_eq '' "$(attention_counts)" 'startup should leave the left side empty'

  attention_hook "$pane" codex first PermissionRequest '{"turn_id":"one","tool_name":"Bash"}'
  count="$(attention_counts)"
  [[ "$count" == *'fg=orange'*'󰹇 1'* ]] || fail "expected one orange request, got [$count]"
}

test_case 'agent attention: permission request is visible across sessions' test_permission_request_count

test_linked_request_counts() {
  local codex claude question session
  command -v tmux >/dev/null || return 0
  prepare_attention
  codex="$(attention_tmux new-session -d -P -F '#{pane_id}' -s first 'sleep 120')"
  claude="$(attention_tmux new-session -d -P -F '#{pane_id}' -s second 'sleep 120')"
  session=46275780-9c0b-4ccc-9607-a291a3d43e52
  attention_hook "$codex" codex first SessionStart
  attention_hook "$claude" claude "$session" SessionStart
  attention_tmux link-window -d -s first: -t second:
  question='{"turn_id":"t1","tool_name":"request_user_input","tool_use_id":"q1"}'
  attention_hook "$codex" codex first PreToolUse "$question"
  attention_hook "$codex" codex first PreToolUse "$question"
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'expected one request across all linked views'

  attention_hook "$claude" claude "$session" PreToolUse '{"tool_name":"AskUserQuestion","tool_use_id":"q2"}'
  [[ "$(attention_counts)" == *'󰹇 2'* ]] || fail 'expected two agents needing input'
  attention_hook "$claude" claude "$session" PostToolUse '{"tool_use_id":"q2"}'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'expected Claude answer to leave one Codex request'
  attention_hook "$codex" codex first PostToolUse "$question"
  assert_eq '' "$(attention_counts)" 'expected no requests after both agents resume'
  attention_hook "$codex" codex first PreToolUse "$question"
  assert_eq '' "$(attention_counts)" 'redelivery of an answered question must stay quiet'
}

test_case 'agent attention: linked views and duplicate requests do not inflate counts' test_linked_request_counts

test_claude_replacement_and_exit() {
  local pane session
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project 'sleep 120')"
  session=1c4ae695-4126-42ed-8420-85d56227adab
  attention_hook "$pane" claude "$session" SessionStart
  attention_hook "$pane" claude "$session" PermissionRequest '{"tool_name":"Bash"}'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'expected a Claude permission request'
  attention_hook "$pane" claude "$session" UserPromptSubmit
  assert_eq '' "$(attention_counts)" 'a new instruction supersedes a permission request'
  attention_hook "$pane" claude "$session" Elicitation '{"elicitation_id":"a"}'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'expected an elicitation'
  attention_hook "$pane" claude "$session" ElicitationResult '{"elicitation_id":"a"}'
  assert_eq '' "$(attention_counts)" 'an elicitation response resumes work'
  attention_hook "$pane" claude "$session" Elicitation '{"elicitation_id":"b"}'
  attention_hook "$pane" claude "$session" SessionEnd
  assert_eq '' "$(attention_counts)" 'an agent exit removes its item'
  attention_hook "$pane" claude "$session" Elicitation '{"elicitation_id":"c"}'
  assert_eq '' "$(attention_counts)" 'a delayed event after exit must stay quiet'
}

test_case 'agent attention: Claude elicitation, instructions and exit' test_claude_replacement_and_exit

test_late_agent_events() {
  local pane
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project 'sleep 120')"
  attention_hook "$pane" codex old SessionStart
  attention_hook "$pane" codex old PermissionRequest '{"turn_id":"one"}'
  attention_hook "$pane" codex new SessionStart
  attention_hook "$pane" codex old PermissionRequest '{"turn_id":"two"}'
  assert_eq '' "$(attention_counts)" 'a request from a previous agent cannot reuse its pane'

  attention_hook "$pane" codex new UserPromptSubmit '{"turn_id":"a"}'
  attention_hook "$pane" codex new UserPromptSubmit '{"turn_id":"b"}'
  attention_hook "$pane" codex new PermissionRequest '{"turn_id":"b"}'
  attention_hook "$pane" codex new UserPromptSubmit '{"turn_id":"a"}'
  attention_hook "$pane" codex new Stop '{"turn_id":"a"}'
  attention_hook "$pane" codex old SessionStart
  attention_hook "$pane" codex old SessionEnd
  attention_hook "$pane" codex new Interrupt '{"turn_id":"a"}'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'late events must preserve the current request'
  attention_hook "$pane" codex new Interrupt '{"turn_id":"b"}'
  assert_eq '' "$(attention_counts)" 'interrupting the current turn clears the request'
}

test_case 'agent attention: late events cannot affect a replacement agent or turn' test_late_agent_events

test_reopened_agent_session() {
  local pane
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -dP -s project -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex old SessionStart
  attention_hook "$pane" codex old SessionEnd
  attention_hook "$pane" codex old SessionStart
  attention_hook "$pane" codex old PermissionRequest
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'reopening the same session should accept requests'
  attention_hook "$pane" codex old SessionEnd
  attention_hook "$pane" codex new SessionStart
  attention_hook "$pane" codex new PermissionRequest
  attention_hook "$pane" codex old SessionStart
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'a previous session cannot displace the live request'
  attention_hook "$pane" codex new Stop
  [[ "$(attention_counts)" == *'󰚩 1'* ]] || fail 'the current session can still finish'
}

test_case 'agent attention: an ended session can reopen until superseded' test_reopened_agent_session

test_request_disappears_on_pane_exit() {
  local pane i
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first PermissionRequest '{"turn_id":"one"}'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'expected an outstanding permission request'
  attention_tmux respawn-pane -k -t "$pane" 'sleep 120'
  for ((i = 0; i < 100; i++)); do
    [[ -n "$(attention_counts)" ]] || break
    sleep 0.02
  done
  assert_eq '' "$(attention_counts)" 'a respawned pane should drop the old request'
  attention_hook "$pane" codex first PermissionRequest '{"turn_id":"one"}'
  assert_eq '' "$(attention_counts)" 'stale hooks after respawn should be ignored'

  attention_hook "$pane" codex second SessionStart
  attention_hook "$pane" codex second PermissionRequest '{"turn_id":"two"}'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'the new agent should be counted'
  attention_tmux kill-pane -t "$pane"
  for ((i = 0; i < 100; i++)); do
    [[ -n "$(attention_counts)" ]] || break
    sleep 0.02
  done
  assert_eq '' "$(attention_counts)" 'a closed pane should drop its request without SessionEnd'
}

test_case 'agent attention: respawn and pane exit drop requests' test_request_disappears_on_pane_exit

test_attached_request_isolation() {
  local pane origin
  command -v tmux >/dev/null || return 0
  prepare_attention
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  origin="$(attention_tmux list-clients -F '#{pane_id}')"
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project 'sleep 120')"
  attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first PermissionRequest '{"turn_id":"one"}'
  assert_eq "$origin" "$(attention_tmux list-clients -F '#{pane_id}')" \
    'a request must leave the client in its starting pane'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'expected an outstanding request'

  stop_tmux_test_client
  mv "$TEST_TMPDIR/client-input" "$TEST_TMPDIR/old-client-input"
  start_tmux_test_client "$ATTENTION_SOCKET" desk
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'reattaching must preserve the request'

  trap 'tmux -L "$ATTENTION_SOCKET-fresh" kill-server >/dev/null 2>&1 || true; cleanup_attention' EXIT
  tmux -L "$ATTENTION_SOCKET-fresh" -f "$HOME/.config/tmux/tmux.conf" new-session -d -s desk 'sleep 120'
  assert_eq '' "$(ATTENTION_SOCKET="$ATTENTION_SOCKET-fresh" attention_counts)" \
    'independent servers start empty'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'starting a new server must leave the request alone'
}

test_case 'agent attention: passive requests persist across reattachment on one server' test_attached_request_isolation

test_claude_process_exit() {
  local pane session owner started window i
  command -v tmux >/dev/null || return 0
  prepare_attention
  mkdir -p "$HOME/.claude/sessions"
  session=8b6314ab-0134-40d9-9318-da521c37649b
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project \
    'sleep 120 & echo $! > "$HOME/owner"; wait; sleep 120')"
  for ((i = 0; i < 100; i++)); do
    [[ ! -s "$HOME/owner" ]] || break
    sleep 0.02
  done
  owner="$(cat "$HOME/owner")"
  started="$(TZ=UTC LC_ALL=C ps -p "$owner" -o lstart= | sed 's/^ *//;s/ *$//')"
  window="$(attention_tmux display-message -p -t "$pane" '#{window_id}')"
  jq -n --argjson pid "$owner" --arg start "$started" --arg session "$session" \
    --arg address "project:$window.$pane" --arg os "$(uname -s)" '{
      kind: "interactive", sessionId: $session, tmux: $address,
      pid: $pid, pidDomain: ($os | ascii_downcase), procStart: $start
    }' >"$HOME/.claude/sessions/$owner.json"
  attention_hook "$pane" claude "$session" SessionStart
  attention_hook "$pane" claude "$session" PermissionRequest
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'expected a Claude request'
  kill "$owner"
  for ((i = 0; i < 100; i++)); do
    kill -0 "$owner" 2>/dev/null || break
    sleep 0.02
  done
  TMUX="$ATTENTION_ADDRESS" "$HOME/.zfuns/taw-agent-status" refresh
  assert_eq '' "$(attention_counts)" 'a confirmed process exit must drop its request'
  attention_hook "$pane" claude "$session" Elicitation
  TMUX="$ATTENTION_ADDRESS" "$HOME/.zfuns/taw-agent-status" sync
  assert_eq '' "$(attention_counts)" 'a late hook cannot revive an exited agent'
}

test_case 'agent attention: Claude process exit clears a request without closing its shell' test_claude_process_exit

test_first_observed_request() {
  local pane
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project 'sleep 120')"
  attention_hook "$pane" codex first PermissionRequest '{"turn_id":"one"}'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'a compatible request can be the first observed hook'
}

test_case 'agent attention: first observed hook can be a request' test_first_observed_request

test_superseded_question_delivery() {
  local pane first second
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -d -P -F '#{pane_id}' -s project 'sleep 120')"
  first='{"tool_name":"request_user_input","tool_use_id":"one","turn_id":"a"}'
  second='{"tool_name":"request_user_input","tool_use_id":"two","turn_id":"a"}'
  attention_hook "$pane" codex first SessionStart
  attention_hook "$pane" codex first PreToolUse "$first"
  attention_hook "$pane" codex first PreToolUse "$second"
  attention_hook "$pane" codex first PreToolUse "$first"
  attention_hook "$pane" codex first PostToolUse "$first"
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'old hooks cannot replace or answer a newer request'
  attention_hook "$pane" codex first PostToolUse "$second"
  assert_eq '' "$(attention_counts)" 'the current question can still be answered'
}

test_case 'agent attention: superseded question delivery leaves the current item intact' \
  test_superseded_question_delivery

test_replaced_server_ignores_old_events() {
  local pane
  command -v tmux >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  attention_tmux kill-server
  attention_tmux -f "$HOME/.config/tmux/tmux.conf" new-session -d -s desk 'sleep 120'
  attention_hook "$pane" codex old PermissionRequest '{"turn_id":"one"}'
  assert_eq '' "$(attention_counts)" 'a reused socket and pane ID should not accept old hooks'
}

test_case 'agent attention: a replacement server ignores late hooks' test_replaced_server_ignores_old_events
