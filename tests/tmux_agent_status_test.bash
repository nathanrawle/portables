TMUX_AGENT_STATUS_CONFIG="$REPO_ROOT/home/.config/tmux/tmux.conf"
TMUX_AGENT_STATUS_BIN=
TMUX_AGENT_STATUS_SOCKET=

cleanup_tmux_agent_status_server() {
  if [[ -n "$TMUX_AGENT_STATUS_BIN" && -n "$TMUX_AGENT_STATUS_SOCKET" ]]; then
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" kill-server \
      >/dev/null 2>&1 || true
  fi
}

setup_tmux_status_formats() {
  unset TMUX TMUX_PANE
  export HOME="$TEST_TMPDIR/home" XDG_CONFIG_HOME="$TEST_TMPDIR/home/.config"
  mkdir -p "$HOME/.local/bin"
  # The format fixtures own the pane state. Background reconciliation must leave it alone.
  printf '#!/bin/sh\nexit 0\n' >"$HOME/.local/bin/taw-agent-status"
  chmod +x "$HOME/.local/bin/taw-agent-status"
  TMUX_AGENT_STATUS_BIN="$(command -v tmux)"
  TMUX_AGENT_STATUS_SOCKET="portables-agent-status-$$-$RANDOM"
  trap cleanup_tmux_agent_status_server EXIT
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" -f "$TMUX_AGENT_STATUS_CONFIG" \
    new-session -d -s "$1" -n "$2" 'sleep 120' \; \
    set-option -g @window_status_index '#I' \; \
    set-option -g @pane_status_index '#{pane_index}'
}

assert_tmux_status_contains() {
  local actual="$1"
  local expected="$2"
  local message="$3"

  [[ "$actual" == *"$expected"* ]] || fail "$message: missing [$expected] in [$actual]"
}

assert_tmux_status_not_contains() {
  local actual="$1"
  local unexpected="$2"
  local message="$3"

  [[ "$actual" != *"$unexpected"* ]] || fail "$message: found [$unexpected] in [$actual]"
}

set_tmux_agent_status() {
  local pane="$1"
  local agent="$2"
  local state="$3"

  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -p -t "$pane" @taw_agent "$agent"
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -p -t "$pane" @taw_agent_state "$state"
}

clear_tmux_agent_status() {
  local pane="$1"

  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -pu -t "$pane" @taw_agent_state >/dev/null 2>&1 || true
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -pu -t "$pane" @taw_agent >/dev/null 2>&1 || true
}

render_tmux_agent_icon() {
  local target="$1"
  local option="$2"

  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    display-message -p -t "$target" "#{E:$option}"
}

test_tmux_status_formats_show_agent_state_and_priority() {
  local first second third fourth state expected actual pane pane_tabs window_tab i
  local inactive_window_tab codex_binding
  local -a panes states icons

  command -v tmux >/dev/null || return 0
  setup_tmux_status_formats agent-status agents
  first="$("$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" display-message -p '#{pane_id}')"
  codex_binding="$("$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    list-keys -T prefix C-x)"
  assert_tmux_status_contains "$codex_binding" '.local/bin/codex-tmux' \
    "expected the Codex shortcut to use the launcher"
  second="$(
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" split-window \
      -d -P -F '#{pane_id}' -t agent-status:agents 'sleep 120'
  )"
  third="$(
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" split-window \
      -d -P -F '#{pane_id}' -t agent-status:agents 'sleep 120'
  )"
  fourth="$(
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" split-window \
      -d -P -F '#{pane_id}' -t agent-status:agents 'sleep 120'
  )"

  states=(idle thinking acknowledged waiting)
  icons=('󰚩' '󰔟' '…' '󰹇')
  for ((i = 0; i < ${#states[@]}; i++)); do
    state="${states[$i]}"
    expected="${icons[$i]}"
    set_tmux_agent_status "$first" codex "$state"
    actual="$(render_tmux_agent_icon "$first" @taw_pane_agent_icon)"
    assert_eq "$expected" "$actual" "unexpected pane icon for $state"
  done

  set_tmux_agent_status "$first" codex thinking
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" set-option -p -t "$first" @taw_question waiting
  assert_eq '󰹇' "$(render_tmux_agent_icon "$first" @taw_pane_agent_icon)"
  assert_eq '󰹇' "$(render_tmux_agent_icon agent-status:agents @taw_window_agent_icon)"
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" set-option -p -t "$first" @taw_question acknowledged
  assert_eq '…' "$(render_tmux_agent_icon "$first" @taw_pane_agent_icon)"
  assert_eq '…' "$(render_tmux_agent_icon agent-status:agents @taw_window_agent_icon)"
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" set-option -pu -t "$first" @taw_question

  set_tmux_agent_status "$first" gemini waiting
  actual="$(render_tmux_agent_icon "$first" @taw_pane_agent_icon)"
  assert_eq "" "$actual" "expected an unsupported agent to have no icon"

  panes=("$first" "$second" "$third" "$fourth")
  for ((i = 0; i < ${#panes[@]}; i++)); do
    set_tmux_agent_status "${panes[$i]}" codex "${states[$i]}"
  done
  actual="$(render_tmux_agent_icon agent-status:agents @taw_window_agent_icon)"
  assert_eq '󰹇' "$actual" "expected waiting to have window priority"

  set_tmux_agent_status "$fourth" codex thinking
  actual="$(render_tmux_agent_icon agent-status:agents @taw_window_agent_icon)"
  assert_eq '…' "$actual" "expected acknowledged to have window priority"

  set_tmux_agent_status "$third" codex idle
  actual="$(render_tmux_agent_icon agent-status:agents @taw_window_agent_icon)"
  assert_eq '󰔟' "$actual" "expected thinking to have window priority"

  set_tmux_agent_status "$second" codex idle
  set_tmux_agent_status "$fourth" codex idle
  actual="$(render_tmux_agent_icon agent-status:agents @taw_window_agent_icon)"
  assert_eq '󰚩' "$actual" "expected idle when no higher-priority state remains"

  for pane in "${panes[@]}"; do
    clear_tmux_agent_status "$pane"
  done
  actual="$(render_tmux_agent_icon agent-status:agents @taw_window_agent_icon)"
  assert_eq "" "$actual" "expected a window without agent state to have no icon"

  window_tab="$(
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" display-message \
      -p -t agent-status:agents '#{E:window-status-current-format}'
  )"
  assert_tmux_status_contains "$window_tab" '*' \
    "expected tmux flags when the window has no agent state"
  inactive_window_tab="$(
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" display-message \
      -p -t agent-status:agents '#{E:window-status-format}'
  )"
  assert_tmux_status_contains "$inactive_window_tab" '*' \
    "expected inactive-format tmux flags when the window has no agent state"

  set_tmux_agent_status "$first" claude waiting
  window_tab="$(
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" display-message \
      -p -t agent-status:agents '#{E:window-status-current-format}'
  )"
  assert_tmux_status_contains "$window_tab" '󰹇' \
    "expected the window icon alongside the window name"
  assert_tmux_status_contains "$window_tab" '*' \
    "expected tmux flags alongside the window icon"
  inactive_window_tab="$(
    "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" display-message \
      -p -t agent-status:agents '#{E:window-status-format}'
  )"
  assert_tmux_status_contains "$inactive_window_tab" '󰹇' \
    "expected the inactive-format icon alongside the window name"
  assert_tmux_status_contains "$inactive_window_tab" '*' \
    "expected inactive-format tmux flags alongside the window icon"

  set_tmux_agent_status "$second" codex thinking
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    select-pane -t "$first" -T 'status fixture'
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    select-pane -t "$second" -T 'status fixture'
  pane_tabs="$(render_tmux_agent_icon agent-status:agents @pane_tabs)"
  assert_tmux_status_contains "$pane_tabs" '󰹇 status fixture' \
    "expected the active pane icon before its title"
  assert_tmux_status_contains "$pane_tabs" '󰔟 status fixture' \
    "expected the inactive pane icon before its title"
}

test_case "tmux agent status: formats show pane state and window priority" \
  test_tmux_status_formats_show_agent_state_and_priority


test_tmux_agent_source_labels() {
  local format actual

  command -v tmux >/dev/null || return 0
  setup_tmux_status_formats source original
  # Keep the label assertions independent of the time spent scanning panes for agent icons.
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" set-option -g @taw_window_agent_icon ''
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    new-session -d -s agents 'sleep 120'
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -t agents @taw_agent_link_session 1
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    link-window -d -s source:original -t agents:
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -w -t source:original @taw_agent_source_sessions 'source, other'

  for format in window-status-format window-status-current-format; do
    actual="$(render_tmux_agent_icon agents:original "$format")"
    assert_tmux_status_contains "$actual" 'source, other' "expected source names in managed tabs"
    assert_tmux_status_not_contains "$actual" original "expected source names to replace the window label"
    actual="$(render_tmux_agent_icon source:original "$format")"
    assert_tmux_status_contains "$actual" original "expected source tabs to retain window names"
    assert_tmux_status_not_contains "$actual" 'source, other' "expected labels only in managed agents"
  done
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -w -t source:original @taw_agent_source_sessions 0
  actual="$(render_tmux_agent_icon agents:original @window_status_name)"
  assert_eq 0 "$actual" "expected a zero-valued source session name to remain visible"
  for format in window-status-format window-status-current-format; do
    actual="$(render_tmux_agent_icon agents:original "$format")"
    assert_tmux_status_contains "$actual" '0 ' "expected numeric source names in managed tabs"
    assert_tmux_status_not_contains "$actual" original "expected zero to replace the window label"
  done
  "$TMUX_AGENT_STATUS_BIN" -L "$TMUX_AGENT_STATUS_SOCKET" \
    set-option -wu -t source:original @taw_agent_source_sessions
  actual="$(render_tmux_agent_icon agents:original @window_status_name)"
  assert_eq original "$actual" "expected the window name when source metadata is missing"
}

test_case "tmux agent status: managed tabs display source session names" \
  test_tmux_agent_source_labels
