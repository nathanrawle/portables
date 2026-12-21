. "$TESTS_DIR/lib/tmux_client.bash"

attention_tmux() {
  tmux -L "$ATTENTION_SOCKET" "$@"
}

cleanup_attention() {
  stop_tmux_test_client
  attention_tmux kill-server >/dev/null 2>&1 || true
}

prepare_attention() {
  unset TMUX TMUX_PANE CLAUDE_CONFIG_DIR
  export HOME="$TEST_TMPDIR/home" TMPDIR="$TEST_TMPDIR"
  export XDG_CONFIG_HOME="$HOME/.config" GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$HOME/.config"
  ln -s "$REPO_ROOT/home/.zfuns" "$HOME/.zfuns"
  ln -s "$REPO_ROOT/home/.config/tmux" "$HOME/.config/tmux"
  ATTENTION_SOCKET="portables-attention-$$-$RANDOM"
  trap cleanup_attention EXIT
  attention_tmux -f "$HOME/.config/tmux/tmux.conf" new-session -d -s desk 'sleep 120'
  ATTENTION_ADDRESS="$(attention_tmux display-message -p '#{socket_path},#{pid},0')"
}

attention_hook() {
  local pane="$1" agent="$2" session="$3" event="$4" fields="${5:-}" command payload
  [[ -n "$fields" ]] || fields='{}'
  command="$(jq -er --arg event "$event" '.hooks[$event][0].hooks[0].command' \
    "$REPO_ROOT/machine-tools/agent-status/$agent.json")"
  payload="$(jq -c --arg session "$session" --arg event "$event" \
    '. + {session_id: $session, hook_event_name: $event}' <<<"$fields")"
  TMUX="$ATTENTION_ADDRESS" TMUX_PANE="$pane" bash -c "$command" <<<"$payload"
}

attention_counts() {
  attention_tmux display-message -p -t desk '#{E:@taw_outstanding}'
}

expect_client_pane() {
  local client="$1" session="$2" pane="$3" actual i
  for ((i = 0; i < 100; i++)); do
    actual="$(attention_tmux list-clients -f "#{==:#{client_name},$client}" -F '#{session_name}:#{pane_id}')"
    [[ "$actual" == "$session:$pane" ]] && return
    sleep 0.02
  done
  fail "expected $client on $session:$pane, got [$actual]"
}

start_attention_peer() {
  local i
  start_tmux_screen "$ATTENTION_SOCKET" desk 100 32
  trap 'stop_tmux_screen; cleanup_attention' EXIT
  for ((i = 0; i < 100; i++)); do
    ATTENTION_PEER="$(attention_tmux list-clients \
      -f "#{!=:#{client_name},$TEST_TMUX_CLIENT_NAME}" -F '#{client_name}')"
    [[ -z "$ATTENTION_PEER" ]] || break
    sleep 0.02
  done
  [[ -n "$ATTENTION_PEER" ]] || fail 'second client did not attach'
}

jump_to_agent() {
  attention_tmux send-keys -K -c "$1" C-M-f
  expect_client_pane "$@"
}

expect_attention_counts() {
  local expected="$1" counts i
  for ((i = 0; i < 100; i++)); do
    counts="$(attention_counts)"
    [[ "$counts" == "$expected" ]] && return
    sleep 0.02
  done
  fail "expected counts [$expected], got [$counts]"
}

return_to_origin() {
  attention_tmux send-keys -K -c "$1" C-M-b
  expect_client_pane "$@"
}
