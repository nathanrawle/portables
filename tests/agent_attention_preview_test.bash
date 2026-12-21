#!/usr/bin/env bash

. "$TESTS_DIR/lib/agent_attention_picker.bash"

test_attention_preview_isolation() {
  local source request review counts
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  source="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  request="$(attention_tmux split-window -dt "$source" -P -F '#{pane_id}' 'echo PendingGrant; cat')"
  review="$(attention_tmux split-window -dt "$source" -hP -F '#{pane_id}' 'echo FinalReport; cat')"
  attention_hook "$request" codex first PermissionRequest
  attention_hook "$review" codex second Stop
  counts="$(attention_counts)"
  start_attention_client 180
  open_attention_picker
  expect_picker PendingGrant
  tmux_screen send-keys Atlas Down
  expect_picker FinalReport
  assert_eq desk "$(attention_tmux list-clients -F '#{session_name}')" 'preview must leave the client in place'
  assert_eq "$source" "$(attention_tmux display-message -p -t Atlas: '#{pane_id}')" \
    'preview must leave the source window on its original pane'
  assert_eq PendingGrant "$(attention_tmux capture-pane -pt "$request")" 'search must not type into the agent'
  assert_eq "$counts" "$(attention_counts)" 'preview must leave the request unseen and the review outstanding'
  tmux_screen send-keys Escape
  expect_picker_closed
}

test_case 'attention picker: wide preview follows selection without visiting an agent' test_attention_preview_isolation

test_attention_preview_toggle() {
  local request review other
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  request="$(attention_tmux new-session -dP -s Atlas-Development -c "$HOME" -F '#{pane_id}' 'echo PendingGrant; cat')"
  review="$(attention_tmux new-session -dP -s Atlas-Review -F '#{pane_id}' 'printf "%71s\n" FinalReport; cat')"
  other="$(attention_tmux new-session -dP -s Beacon -F '#{pane_id}' 'sleep 120')"
  attention_hook "$request" codex first PermissionRequest
  attention_hook "$review" codex second Stop
  start_attention_client 80
  open_attention_picker
  # The full row only fits when the preview is hidden.
  expect_picker 'Atlas-Development .*permission'
  tmux_screen send-keys Atlas Down Tab
  expect_picker FinalReport
  attention_hook "$other" codex third PermissionRequest
  expect_picker '2/3'
  expect_picker FinalReport
  tmux_screen send-keys Tab
  expect_picker 'Atlas-Development .*permission'
  expect_picker 'attention> Atlas'
  tmux_screen send-keys Enter
  expect_picker_closed
  assert_eq "$review" "$(attention_tmux list-clients -F '#{pane_id}')" 'toggle must preserve the highlighted agent'
}

test_case 'attention picker: narrow preview toggles without losing search or selection' test_attention_preview_toggle

test_live_attention_preview() {
  local pane i
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  prepare_attention
  pane="$(attention_tmux new-session -dP -s Atlas -y 50 -F '#{pane_id}' bash -c \
    'echo InitialOutput; tmux wait-for update; printf "%s\n" {1..40}; echo LatestOutput; cat')"
  attention_hook "$pane" codex first PermissionRequest
  start_attention_client 180
  open_attention_picker
  expect_picker InitialOutput
  attention_tmux wait-for -S update
  expect_picker LatestOutput
  attention_tmux kill-pane -t "$pane"
  expect_picker '0/0'
  # fzf updates the match count and clears the old preview in separate frames.
  for ((i = 0; i < 20; i++)); do
    [[ "$(tmux_screen capture-pane -p)" == *LatestOutput* ]] || break
    sleep 0.02
  done
  (( i < 20 )) || fail 'a closed pane left a stale preview'
  tmux_screen send-keys Escape
  expect_picker_closed
}

test_case 'attention picker: live preview follows new terminal output and clears on exit' test_live_attention_preview

test_stable_attention_preview() {
  local pane
  command -v tmux >/dev/null && command -v fzf >/dev/null || return 0
  export REAL_FZF="$(command -v fzf)"
  mkdir -p "$TEST_TMPDIR/bin"
  # Identical screens can hide a redraw between terminal snapshots.
  cat >"$TEST_TMPDIR/bin/fzf" <<'FZF'
#!/usr/bin/env bash
exec "$REAL_FZF" "$@" --with-shell "observe-preview -c"
FZF
  cat >"$TEST_TMPDIR/bin/observe-preview" <<'OBSERVE'
#!/usr/bin/env bash
case "$2" in
  *picker-preview*) echo preview >>"$HOME/previews" ;;
esac
exec bash "$@"
OBSERVE
  chmod +x "$TEST_TMPDIR/bin/"*
  export PATH="$TEST_TMPDIR/bin:$PATH"
  prepare_attention
  pane="$(attention_tmux new-session -dP -s Atlas -F '#{pane_id}' 'echo StableOutput; cat')"
  attention_hook "$pane" codex first PermissionRequest
  start_attention_client
  open_attention_picker
  expect_picker StableOutput
  sleep 2.4
  assert_eq preview "$(cat "$HOME/previews")" 'static output should render only once'
}

test_case 'attention picker: unchanged preview stays still across timer ticks' test_stable_attention_preview
