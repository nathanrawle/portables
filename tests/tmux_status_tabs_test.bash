#!/usr/bin/env bash

. "$TESTS_DIR/lib/tmux_screen.bash"

tabs_tmux() {
  tmux -L "$TABS_SOCKET" "$@"
}

prepare_status_tabs() {
  unset TMUX TMUX_PANE
  export HOME="$TEST_TMPDIR/home" XDG_CONFIG_HOME="$TEST_TMPDIR/home/.config"
  export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$XDG_CONFIG_HOME" "$HOME/.local"
  ln -s "$REPO_ROOT/home/.local/bin" "$HOME/.local/bin"
  ln -s "$REPO_ROOT/home/.config/tmux" "$XDG_CONFIG_HOME/tmux"
  TABS_SOCKET="portables-tabs-$$-$RANDOM"
  trap 'tabs_tmux kill-server >/dev/null 2>&1 || true' EXIT
  local project="$HOME/${3:-project}"
  mkdir -p "$project"
  cd "$project"
  tabs_tmux -f "$HOME/.config/tmux/tmux.conf" new-session -d -s desk 'sleep 120'
  git init -q -b "${2:-work}"
  tabs_tmux rename-window -t desk code
  tabs_tmux new-window -d -t desk -n docs 'sleep 120'
  tabs_tmux select-pane -t desk:code -T edit
  tabs_tmux split-window -d -t desk:code 'sleep 120'
  tabs_tmux select-pane -t desk:code.2 -T test
  start_tmux_screen "$TABS_SOCKET" desk "$1"
  trap 'stop_tmux_screen; tabs_tmux kill-server >/dev/null 2>&1 || true' EXIT
}

tabs_status() {
  TMUX="$(tabs_tmux display-message -p '#{socket_path},#{pid},0')" "$HOME/.local/bin/taw-agent-status" "$@"
}

wait_for_status_rows() {
  local i rows
  for ((i = 0; i < 160; i++)); do
    rows="$(tmux_screen capture-pane -p | tail -n 2)"
    window_row="${rows%%$'\n'*}"
    pane_row="${rows#*$'\n'}"
    [[ "$window_row" == *"$1"* && "$pane_row" == *"$2"* ]] && return 0
    sleep 0.05
  done
  fail "expected [$1] and [$2] on status rows, got [$rows]"
}

test_quoted_paths() {
  local window_row pane_row expected project="Pat's \"notes\""
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 181 work "$project"
  expected="$("$HOME/.config/tmux/wspath" "$HOME/$project")"
  expected="${expected##*/}"
  wait_for_status_rows "$expected" "$expected"
  tabs_tmux set -g 'status-format[0]' 'title=#{E:@title_path}'
  wait_for_status_rows 'title=' "$expected"
  wait_for_status_rows "$expected" "$expected"
}

test_case 'tmux status: preserve quotes in session, pane and title paths' test_quoted_paths

test_centred_window_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 181
  wait_for_status_rows ' ^ code *   k docs ' 'on  work'
  assert_eq ' ^ code *   k docs   ' "${window_row:80:21}" "window tabs shifted in [$window_row]"
}

test_case 'tmux status: window tabs centre across the full terminal' test_centred_window_tabs

test_centred_pane_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 181
  wait_for_status_rows 'desk:1.1' 'project on  work'
  assert_eq ' > edit   k test ' "${pane_row:82:17}" "pane tabs shifted in [$pane_row]"
}

test_case 'tmux status: pane tabs centre with an asymmetric path and branch' test_centred_pane_tabs

test_narrow_window_tabs() {
  local window_row pane_row pane
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 101
  wait_for_status_rows ' ^ code *   k docs ' 'project on  work'
  assert_eq ' ^ code *   k docs   ' "${window_row:40:21}" "window tabs shifted in [$window_row]"
  assert_eq ' > edit   k test ' "${pane_row:42:17}" "pane tabs shifted in [$pane_row]"

  pane="$(tabs_tmux new-session -d -P -F '#{pane_id}' -s other 'sleep 120')"
  tabs_status set codex thinking "$pane"
  wait_for_status_rows '󰔟 1' 'project on  work'
  assert_eq ' ^ code *   k docs   ' "${window_row:40:21}" "agent count shifted tabs in [$window_row]"

  tmux_screen send-keys -l $'\034'
  wait_for_status_rows '..  desk:1.1' 'project on  work'
  [[ "$window_row" == '󰔟 1 '*'^ code *   k docs '*'(C-\)->...  desk:1.1'* ]] ||
    fail "prefix, tabs or session lost in [$window_row]"
}

test_case 'tmux status: narrow tabs make room for the prefix without clipping it' test_narrow_window_tabs

test_narrow_pane_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 101 feature/detailed-status-check
  wait_for_status_rows ' ^ code *   k docs ' 'project on  feature/detailed-status-check'
  [[ "$pane_row" == *' > edit   k test '*'pwd='*'project on  feature/detailed-status-check'* ]] ||
    fail "tabs, path or branch lost in [$pane_row]"
}

test_case 'tmux status: narrow pane tabs leave room for the path and branch' test_narrow_pane_tabs

test_cramped_window_tabs() {
  local window_row pane_row pane
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 45
  pane="$(tabs_tmux new-session -d -P -F '#{pane_id}' -s other 'sleep 120')"
  tabs_status set codex thinking "$pane"
  tabs_tmux rename-session -t desk client-with-a-longer-name
  wait_for_status_rows '󰔟 1' 'project on  work'
  [[ "$window_row" == '󰔟 1 '*'^ code *'*'client-with-a-'* ]] ||
    fail "lost the count, active tab or session in [$window_row]"
}

test_case 'tmux status: keep the active window accessible on cramped terminals' test_cramped_window_tabs

test_cramped_pane_tabs() {
  local window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 45 feature/detailed-status-check
  tabs_tmux select-pane -t desk:code.2
  wait_for_status_rows 'desk:1.2' 'project on  feature'
  [[ "$pane_row" == *' > test '*'pwd='*'project on  feature'* ]] ||
    fail "lost the active pane, path or branch in [$pane_row]"
}

test_case 'tmux status: keep the selected pane accessible on cramped terminals' test_cramped_pane_tabs

test_server_counts() {
  local pane other i window_row pane_row
  command -v tmux >/dev/null || return 0
  prepare_status_tabs 181
  pane="$(tabs_tmux new-session -dP -s Atlas -F '#{pane_id}' 'sleep 120')"
  other="$(tabs_tmux split-window -dt "$pane" -P -F '#{pane_id}' 'sleep 120')"
  tabs_tmux link-window -d -s Atlas: -t desk:
  tabs_tmux select-pane -t "$other"
  tabs_status set codex waiting "$pane"
  tabs_status set claude thinking "$other"
  wait_for_status_rows '󰹇 1 󰔟 1' 'project on  work'
  # Focus acknowledgement deliberately skips a busy lock. Set the counted state directly.
  tabs_tmux set-option -p -t "$pane" @taw_agent_state acknowledged
  tabs_status set claude idle "$other"
  wait_for_status_rows '… 1 󰚩 1' 'project on  work'
  tabs_tmux respawn-pane -k -t "$other" 'sleep 120'
  assert_eq '#[fg=yellow]… 1 #[default]' "$(tabs_status counts)" 'ignore a replacement process'
  tabs_tmux kill-pane -t "$pane"
  assert_eq '' "$(tabs_status counts)" 'hide zero counts'
  wait_for_status_rows 'desk:1.1' 'project on  work'
  for ((i = 0; i < 150; i++)); do
    window_row="$(tmux_screen capture-pane -p | tail -n 2 | head -n 1)"
    [[ "$window_row" == ' '* ]] && return 0
    sleep 0.05
  done
  fail "empty server still displays counts in [$window_row]"
}

test_case 'tmux status: count live agents once across linked sessions' test_server_counts
