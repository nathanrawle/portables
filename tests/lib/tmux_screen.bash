# A second, detached server gives a real tmux client a terminal we can capture and type into.
tmux_screen() {
  tmux -L "$TEST_TMUX_SCREEN_SOCKET" "$@"
}

start_tmux_screen() {
  local socket="$1" session="$2" width="${3:-181}" height="${4:-24}"
  TEST_TMUX_SCREEN_SOCKET="$socket-screen"
  tmux_screen -f /dev/null new-session -d -x "$width" -y "$height" \
    env -u TMUX -u TMUX_PANE TERM=xterm-256color tmux -L "$socket" attach-session -t "$session" \
    \; set-option -g status off
}

stop_tmux_screen() {
  tmux_screen kill-server >/dev/null 2>&1 || true
}
