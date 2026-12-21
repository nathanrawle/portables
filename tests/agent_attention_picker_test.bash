#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention_picker.bash"

test_empty_attention_picker() {
  local pane
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  start_attention_client
  open_attention_picker
  tmux_screen send-keys Enter K Z U
  expect_picker 'attention> KZU'
  pane="$(attention_tmux new-session -dP -s Atlas -c "$HOME" -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first PermissionRequest
  expect_picker '0/1'
  tmux_screen send-keys Enter X
  expect_picker 'attention> KZUX'
  tmux_screen send-keys Escape
  expect_picker_closed
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'Escape must leave the client in place'
}

test_case 'attention picker: empty queue remains open for search and cancellation' test_empty_attention_picker

test_attention_picker_search() {
  local repo pane project other client origin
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
  client="$(attention_tmux list-clients -F '#{client_name}')"
  origin="$(attention_tmux list-clients -F '#{pane_id}')"
  open_attention_picker
  expect_picker '◉ +Atlas +feat/KZU +Codex +question +<1m'
  tmux_screen send-keys -l 'Atlas KZU Codex question'
  expect_picker '1/2'
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'search must stay in place'
  [[ "$(attention_counts)" == *'󰹇 2'* ]] || fail 'highlighting must leave both requests unseen'
  tmux_screen send-keys Enter
  expect_picker_closed
  assert_eq "Atlas:$pane" "$(attention_tmux list-clients -F '#{session_name}:#{pane_id}')" \
    'the filtered result should open in the original project'
  [[ "$(attention_counts)" == *'󰹇 1 '*'… 1 '* ]] || fail 'only the selected request should be acknowledged'
  return_to_origin "$client" desk "$origin"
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

test_live_attention_picker() {
  local first second third fourth i query=KZUKZUKZUKZUKZUKZUKZU
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  mkdir -p "$TEST_TMPDIR/bin"
  # Hold fzf's first snapshot read so typing always overlaps a real reload.
  cat >"$TEST_TMPDIR/bin/cat" <<'CAT'
#!/usr/bin/env bash
if [[ -n "$FZF_ACTION" && -f "$1" ]] && mkdir "$HOME/reloading" 2>/dev/null; then
  tmux wait-for deliver
fi
exec /bin/cat "$@"
CAT
  chmod +x "$TEST_TMPDIR/bin/cat"
  export PATH="$TEST_TMPDIR/bin:$PATH"
  prepare_attention
  first="$(attention_tmux new-session -dP -s "$query-first" -c "$HOME" -F '#{pane_id}' 'sleep 120')"
  second="$(attention_tmux new-session -dP -s "$query-second" -c "$HOME" -F '#{pane_id}' 'sleep 120')"
  third="$(attention_tmux new-session -dP -s "$query-third" -c "$HOME" -F '#{pane_id}' 'echo ThirdReport; sleep 120')"
  fourth="$(attention_tmux new-session -dP -s "$query-fourth" -c "$HOME" -F '#{pane_id}' 'sleep 120')"
  attention_hook "$first" codex first PermissionRequest
  attention_hook "$second" codex second PreToolUse '{"tool_name":"request_user_input"}'
  attention_hook "$third" codex third Stop
  start_attention_client
  open_attention_picker
  expect_picker '3/3'
  tmux_screen send-keys Down
  attention_hook "$fourth" codex fourth Stop
  for ((i = 0; i < 150; i++)); do
    [[ ! -d "$HOME/reloading" ]] || break
    sleep 0.02
  done
  [[ -d "$HOME/reloading" ]] || fail 'fzf did not start a reload'
  tmux_screen send-keys -l "$query"
  expect_picker "attention> $query"
  tmux_screen send-keys Down
  expect_picker ThirdReport
  attention_tmux wait-for -S deliver
  expect_picker '4/4'
  attention_tmux kill-pane -t "$first"
  expect_picker '3/3'
  attention_hook "$third" codex third PermissionRequest
  expect_picker 'third .*permission'
  expect_picker "attention> $query"
  tmux_screen send-keys Enter
  expect_picker_closed
  assert_eq "$third" "$(attention_tmux list-clients -F '#{pane_id}')" 'the highlighted agent moved to row two'
}

test_case 'attention picker: live changes preserve rapid input and highlighted agent' test_live_attention_picker

test_attention_picker_stale_enter() {
  local pane i
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  export REAL_FZF="$(command -v fzf)"
  mkdir -p "$TEST_TMPDIR/bin"
  # Delay delivery of the real selection so an identical question can arrive after Enter.
  cat >"$TEST_TMPDIR/bin/fzf" <<'FZF'
#!/usr/bin/env bash
"$REAL_FZF" "$@" || exit $?
: >"$HOME/accepted"
tmux wait-for deliver
FZF
  chmod +x "$TEST_TMPDIR/bin/fzf"
  export PATH="$TEST_TMPDIR/bin:$PATH"
  prepare_attention
  pane="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  attention_hook "$pane" codex first PreToolUse '{"tool_name":"request_user_input","tool_use_id":"before"}'
  start_attention_client
  open_attention_picker
  expect_picker 'Atlas .*question'
  tmux_screen send-keys Enter
  for ((i = 0; i < 150; i++)); do
    [[ ! -f "$HOME/accepted" ]] || break
    sleep 0.02
  done
  [[ -f "$HOME/accepted" ]] || fail 'fzf did not accept the question'
  attention_hook "$pane" codex first PreToolUse '{"tool_name":"request_user_input","tool_use_id":"after"}'
  attention_tmux wait-for -S deliver
  expect_picker_closed
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'a stale jump must not switch projects'
  [[ "$(attention_counts)" == *'󰹇 1'* ]] || fail 'the replacement must remain unseen'
}

test_case 'attention picker: pending Enter skips an identical new question' test_attention_picker_stale_enter

test_attention_picker_fzf_error() {
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  export REAL_FZF="$(command -v fzf)"
  mkdir -p "$TEST_TMPDIR/bin"
  # The installed fzf may support every option, so force the compatibility error.
  cat >"$TEST_TMPDIR/bin/fzf" <<'FZF'
#!/usr/bin/env bash
exec "$REAL_FZF" --unsupported-option "$@"
FZF
  chmod +x "$TEST_TMPDIR/bin/fzf"
  export PATH="$TEST_TMPDIR/bin:$PATH"
  prepare_attention
  start_attention_client
  tmux_screen send-keys 'C-\' Q
  expect_picker 'requires fzf 0.73 or newer'
  tmux_screen send-keys Escape
  expect_picker_closed
}

test_case 'attention picker: show fzf startup guidance until Escape' test_attention_picker_fzf_error

test_agent_overview() {
  local pane other client
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux display-message -p -t desk '#{pane_id}')"
  other="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  attention_hook "$other" codex other UserPromptSubmit
  start_attention_client
  client="$(attention_tmux list-clients -F '#{client_name}')"
  attention_hook "$pane" codex current Stop
  open_attention_picker
  expect_picker 'desk .*review'
  tmux_screen send-keys Escape
  expect_picker_closed
  open_attention_picker
  expect_picker 'desk .*review'
  expect_picker 'Atlas .*working'
  attention_hook "$pane" codex current UserPromptSubmit
  expect_picker 'desk .*working'
  attention_hook "$pane" codex current Interrupt
  expect_picker 'desk .*idle'
  [[ "$(attention_tmux display-message -p '#{E:status-left}')" == *'󰔟 1 '*'○ 1 '* ]] || fail 'missing working or idle count'
  tmux_screen send-keys -l Atlas
  expect_picker '1/2'
  tmux_screen send-keys Enter
  expect_picker_closed
  expect_client_pane "$client" Atlas "$other"
  return_to_origin "$client" desk "$pane"
  tmux_screen send-keys C-M-f
  expect_picker 'No agents need attention'
}

test_case 'attention picker: Escape preserves current review and all live agents stay visible' test_agent_overview
