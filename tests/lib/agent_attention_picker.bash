. "$TESTS_DIR/lib/agent_attention.bash"
. "$TESTS_DIR/lib/tmux_screen.bash"

start_attention_client() {
  local width="${1:-180}" i
  start_tmux_screen "$ATTENTION_SOCKET" desk "$width" 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  for ((i = 0; i < 150; i++)); do
    [[ -z "$(attention_tmux list-clients)" ]] || return 0
    sleep 0.02
  done
  fail 'attention client did not attach'
}

expect_picker() {
  local pattern="$1" screen i
  for ((i = 0; i < 150; i++)); do
    screen="$(tmux_screen capture-pane -p)"
    [[ "$screen" =~ $pattern ]] && return 0
    sleep 0.02
  done
  fail "expected [$pattern] in picker, got [$screen]"
}

open_attention_picker() {
  tmux_screen send-keys 'C-\' Q
  expect_picker 'attention> '
}

expect_picker_closed() {
  local screen i
  for ((i = 0; i < 150; i++)); do
    screen="$(tmux_screen capture-pane -p)"
    [[ "$screen" == *'─ taw ─'* ]] || return 0
    sleep 0.02
  done
  fail "expected the picker to close, got [$screen]"
}

delay_picker_key() {
  export HELD_PICKER_KEY="$1"
  export REAL_FZF="$(command -v fzf)"
  mkdir -p "$TEST_TMPDIR/bin"
  # Another hook can replace the highlighted item between a keypress and its handler.
  cat >"$TEST_TMPDIR/bin/fzf" <<'FZF'
#!/usr/bin/env bash
exec "$REAL_FZF" "$@" --with-shell "hold-key -c"
FZF
  cat >"$TEST_TMPDIR/bin/hold-key" <<'HOLD'
#!/usr/bin/env bash
if [[ "$FZF_KEY" == "$HELD_PICKER_KEY" ]] && mkdir "$HOME/pending" 2>/dev/null; then
  tmux wait-for deliver
fi
exec bash "$@"
HOLD
  chmod +x "$TEST_TMPDIR/bin/fzf" "$TEST_TMPDIR/bin/hold-key"
  export PATH="$TEST_TMPDIR/bin:$PATH"
}

expect_pending_picker_key() {
  local i
  for ((i = 0; i < 150; i++)); do
    [[ ! -d "$HOME/pending" ]] || break
    sleep 0.02
  done
  [[ -d "$HOME/pending" ]] || fail "fzf did not capture $HELD_PICKER_KEY"
}
