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
