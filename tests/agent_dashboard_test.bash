#!/usr/bin/env bash

DASHBOARD_SCRIPT="$REPO_ROOT/home/.local/bin/taw-agent-dashboard"
DASHBOARD_STATUS="$REPO_ROOT/home/.local/bin/taw-agent-status"

make_dashboard_tmux_wrapper() {
  local root="$1" bin="$1/bin"

  mkdir -p "$bin"
  cat >"$bin/tmux" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

tmux_flags=()
if [[ "${1:-}" = -u ]]; then
  tmux_flags+=( -u )
  shift
fi

{
  first=1
  for arg in "$@"; do
    if [[ $first -eq 1 ]]; then
      printf '%s' "$arg"
      first=0
    else
      printf '\t%s' "$arg"
    fi
  done
  printf '\n'
} >>"$TAW_DASHBOARD_TMUX_LOG"
if [[ "${TAW_DASHBOARD_FAIL_LINK_WINDOW:-0}" = 1 && "$1" = link-window \
  && ! -e "$TAW_DASHBOARD_LINK_FAILURE_MARKER" ]]; then
  : >"$TAW_DASHBOARD_LINK_FAILURE_MARKER"
  exit 1
fi
if [[ "${TAW_DASHBOARD_FAIL_DISPLAY_MESSAGE:-0}" = 1 \
  && "$1" = display-message ]]; then
  display_count=0
  [[ -f "$TAW_DASHBOARD_DISPLAY_FAILURE_MARKER" ]] \
    && display_count="$(<"$TAW_DASHBOARD_DISPLAY_FAILURE_MARKER")"
  display_count=$((display_count + 1))
  printf '%s\n' "$display_count" >"$TAW_DASHBOARD_DISPLAY_FAILURE_MARKER"
  ((display_count == ${TAW_DASHBOARD_FAIL_DISPLAY_AT:-2})) && exit 1
fi
if [[ "${TAW_DASHBOARD_FAIL_LIST_WINDOWS:-0}" = 1 \
  && "$1" = list-windows && ! -e "$TAW_DASHBOARD_LIST_FAILURE_MARKER" ]]; then
  : >"$TAW_DASHBOARD_LIST_FAILURE_MARKER"
  exit 1
fi
if [[ "${TAW_DASHBOARD_FAIL_HAS_SESSION:-0}" = 1 \
  && "$1" = has-session ]]; then
  exit 1
fi
if [[ "${TAW_DASHBOARD_FAIL_KILL_SESSION:-0}" = 1 \
  && "$1" = kill-session ]]; then
  exit 1
fi
if [[ "${TAW_DASHBOARD_FAIL_KILL_SESSION_ONCE:-0}" = 1 \
  && "$1" = kill-session && ! -e "${TAW_DASHBOARD_KILL_FAILURE_MARKER}" ]]; then
  : >"${TAW_DASHBOARD_KILL_FAILURE_MARKER}"
  exit 1
fi
exec "$TAW_DASHBOARD_REAL_TMUX" -L "$TAW_DASHBOARD_SOCKET" -f /dev/null "${tmux_flags[@]}" "$@"
EOF
  chmod +x "$bin/tmux"
  cat >"$bin/mv" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "${TAW_DASHBOARD_FAIL_STATE_WRITE_ONCE:-0}" = 1 \
  && "$1" = -f && ! -e "${TAW_DASHBOARD_STATE_WRITE_FAILURE_MARKER}" ]]; then
  : >"${TAW_DASHBOARD_STATE_WRITE_FAILURE_MARKER}"
  exit 1
fi
if [[ "${TAW_DASHBOARD_FAIL_STATE_WRITE_AT:-0}" =~ ^[1-9][0-9]*$ \
  && "$1" = -f ]]; then
  state_write_count=0
  [[ -e "${TAW_DASHBOARD_STATE_WRITE_COUNT_MARKER}" ]] \
    && state_write_count="$(<"$TAW_DASHBOARD_STATE_WRITE_COUNT_MARKER")"
  state_write_count=$((state_write_count + 1))
  printf '%s\n' "$state_write_count" >"$TAW_DASHBOARD_STATE_WRITE_COUNT_MARKER"
  ((state_write_count == TAW_DASHBOARD_FAIL_STATE_WRITE_AT)) && exit 1
fi
exec "${TAW_DASHBOARD_REAL_MV}" "$@"
EOF
  chmod +x "$bin/mv"
  printf '%s\n' "$bin"
}

make_dashboard_osascript() {
  local root="$1" bin

  bin="$root/bin"

  mkdir -p "$bin"
  cat >"$bin/osascript" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

script="$(cat)"
mode="${2:-}"
{
  printf 'mode=%s\n' "$mode"
  case "$mode" in
    close-terminal|close|focus) printf 'target=%s\n' "${3:-}" ;;
  esac
  printf '%s\n' "$script"
} >>"$TAW_DASHBOARD_OSASCRIPT_LOG"

case "$mode" in
  health)
    if [[ -n "${TAW_FAKE_GHOSTTY_HEALTH_GATE:-}" ]]; then
      : >"$TAW_FAKE_GHOSTTY_HEALTH_GATE.entered"
      deadline=$((SECONDS + 10))
      while [[ ! -e "$TAW_FAKE_GHOSTTY_HEALTH_GATE.release" ]]; do
        [[ -e "$TAW_FAKE_GHOSTTY_HEALTH_GATE.entered" ]] || exit 1
        (( SECONDS < deadline )) || exit 1
        sleep 0.05
      done
    fi
    if [[ "${TAW_FAKE_GHOSTTY_RUNNING:-1}" = 0 \
      && "$script" != *'application "Ghostty" is running'* ]]; then
      printf 'launched=1\n' >>"$TAW_DASHBOARD_OSASCRIPT_LOG"
    fi
    [[ "${TAW_FAKE_GHOSTTY_HEALTH_ERROR:-0}" = 1 ]] && exit 1
    if [[ -n "${TAW_FAKE_GHOSTTY_MISSING_WINDOW:-}" \
      && "${3:-}" = "$TAW_FAKE_GHOSTTY_MISSING_WINDOW" ]]; then
      printf '0\n'
      exit 0
    fi
    printf '%s\n' "${TAW_FAKE_GHOSTTY_HEALTH:-1}"
    ;;
  terminals-health)
    [[ "${TAW_FAKE_GHOSTTY_TERMINALS_HEALTH_ERROR:-0}" = 1 ]] && exit 1
    printf '%s\n' "$([[ "${TAW_FAKE_GHOSTTY_MISSING_TERMINAL:-0}" = 1 ]] \
      && printf 0 || printf 1)"
    ;;
  build)
    [[ "${TAW_FAKE_GHOSTTY_BUILD_ERROR:-0}" = 1 ]] && exit 1
    if [[ -n "${TAW_FAKE_GHOSTTY_UNLINK_SOURCE:-}" ]]; then
      TMUX=/tmp HOME="${TAW_FAKE_GHOSTTY_UNLINK_HOME:?}" \
        TAW_AGENT_LINK_REAL_TMUX="$TAW_DASHBOARD_REAL_TMUX" \
        TAW_AGENT_LINK_SOCKET="$TAW_DASHBOARD_SOCKET" \
        "$TAW_FAKE_GHOSTTY_UNLINK_HOME/.local/bin/taw-agent-status" unlink \
        "$TAW_FAKE_GHOSTTY_UNLINK_SOURCE"
    fi
    printf '%s' "${TAW_FAKE_GHOSTTY_BUILD:?}"
    ;;
  close-terminal)
    [[ "${TAW_FAKE_GHOSTTY_CLOSE_TERMINAL_ERROR:-0}" = 1 ]] && exit 1
    printf '1\n'
    ;;
  close|focus)
    if [[ "$mode" = focus ]]; then
      [[ "${TAW_FAKE_GHOSTTY_FOCUS_ERROR:-0}" = 1 ]] && exit 1
      printf '%s\n' "${TAW_FAKE_GHOSTTY_FOCUS_RESULT:-1}"
      exit 0
    fi
    if [[ "$mode" = close && ${TAW_FAKE_GHOSTTY_CLOSE_ERROR_COUNT:-0} -gt 0 ]]; then
      close_count=0
      [[ -e "$TAW_FAKE_GHOSTTY_CLOSE_ERROR_MARKER" ]] \
        && close_count="$(<"$TAW_FAKE_GHOSTTY_CLOSE_ERROR_MARKER")"
      if ((close_count < TAW_FAKE_GHOSTTY_CLOSE_ERROR_COUNT)); then
        printf '%s\n' "$((close_count + 1))" >"$TAW_FAKE_GHOSTTY_CLOSE_ERROR_MARKER"
        exit 1
      fi
    fi
    if [[ "$mode" = close && "${TAW_FAKE_GHOSTTY_CLOSE_ERROR_ONCE:-0}" = 1 \
      && ! -e "$TAW_FAKE_GHOSTTY_CLOSE_ERROR_MARKER" ]]; then
      : >"$TAW_FAKE_GHOSTTY_CLOSE_ERROR_MARKER"
      exit 1
    fi
    printf '1\n'
    ;;
  *)
    exit 2
    ;;
esac
EOF
  chmod +x "$bin/osascript"
  printf '%s\n' "$bin"
}

cleanup_dashboard_server() {
  if [[ -n "${DASHBOARD_REAL_TMUX:-}" && -n "${DASHBOARD_SOCKET:-}" ]]; then
    "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" kill-server >/dev/null 2>&1 || true
  fi
}

run_dashboard() {
  local bin="$1" real_mv state_file tmux_environment runtime_dir
  shift
  real_mv="$(command -v mv)"
  state_file="${TAW_AGENT_DASHBOARD_STATE_FILE:-$TEST_TMPDIR/dashboard.state}"
  [[ "${TAW_DASHBOARD_USE_DEFAULT_STATE:-0}" = 1 ]] && state_file=
  tmux_environment="${TAW_DASHBOARD_TMUX-/tmp}"
  runtime_dir="${TAW_DASHBOARD_RUNTIME_DIR:-}"

  TMUX="$tmux_environment" XDG_RUNTIME_DIR="$runtime_dir" PATH="$bin:$PATH" \
    TAW_DASHBOARD_REAL_TMUX="$DASHBOARD_REAL_TMUX" \
    TAW_DASHBOARD_SOCKET="$DASHBOARD_SOCKET" \
    TAW_DASHBOARD_TMUX_LOG="$TEST_TMPDIR/tmux.log" \
    TAW_DASHBOARD_OSASCRIPT_LOG="$TEST_TMPDIR/osascript.log" \
    TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    TAW_AGENT_DASHBOARD_OSASCRIPT="$bin/osascript" \
    TAW_DASHBOARD_FAIL_LINK_WINDOW="${TAW_DASHBOARD_FAIL_LINK_WINDOW:-0}" \
    TAW_DASHBOARD_LINK_FAILURE_MARKER="$TEST_TMPDIR/link-window-failure" \
    TAW_DASHBOARD_FAIL_DISPLAY_MESSAGE="${TAW_DASHBOARD_FAIL_DISPLAY_MESSAGE:-0}" \
    TAW_DASHBOARD_DISPLAY_FAILURE_MARKER="$TEST_TMPDIR/display-message-failure" \
    TAW_DASHBOARD_FAIL_LIST_WINDOWS="${TAW_DASHBOARD_FAIL_LIST_WINDOWS:-0}" \
    TAW_DASHBOARD_LIST_FAILURE_MARKER="$TEST_TMPDIR/list-windows-failure" \
    TAW_DASHBOARD_FAIL_HAS_SESSION="${TAW_DASHBOARD_FAIL_HAS_SESSION:-0}" \
    TAW_DASHBOARD_FAIL_KILL_SESSION="${TAW_DASHBOARD_FAIL_KILL_SESSION:-0}" \
    TAW_DASHBOARD_FAIL_KILL_SESSION_ONCE="${TAW_DASHBOARD_FAIL_KILL_SESSION_ONCE:-0}" \
    TAW_DASHBOARD_KILL_FAILURE_MARKER="$TEST_TMPDIR/kill-session-failure" \
    TAW_DASHBOARD_FAIL_STATE_WRITE_ONCE="${TAW_DASHBOARD_FAIL_STATE_WRITE_ONCE:-0}" \
    TAW_DASHBOARD_STATE_WRITE_FAILURE_MARKER="$TEST_TMPDIR/state-write-failure" \
    TAW_DASHBOARD_FAIL_STATE_WRITE_AT="${TAW_DASHBOARD_FAIL_STATE_WRITE_AT:-0}" \
    TAW_DASHBOARD_STATE_WRITE_COUNT_MARKER="$TEST_TMPDIR/state-write-count" \
    TAW_DASHBOARD_REAL_MV="$real_mv" \
    TAW_FAKE_GHOSTTY_RUNNING="${TAW_FAKE_GHOSTTY_RUNNING:-1}" \
    TAW_FAKE_GHOSTTY_BUILD_ERROR="${TAW_FAKE_GHOSTTY_BUILD_ERROR:-0}" \
    TAW_FAKE_GHOSTTY_BUILD="${TAW_FAKE_GHOSTTY_BUILD:-}" \
    TAW_FAKE_GHOSTTY_HEALTH="${TAW_FAKE_GHOSTTY_HEALTH:-1}" \
    TAW_FAKE_GHOSTTY_HEALTH_GATE="${TAW_FAKE_GHOSTTY_HEALTH_GATE:-}" \
    TAW_FAKE_GHOSTTY_HEALTH_ERROR="${TAW_FAKE_GHOSTTY_HEALTH_ERROR:-0}" \
    TAW_FAKE_GHOSTTY_MISSING_TERMINAL="${TAW_FAKE_GHOSTTY_MISSING_TERMINAL:-0}" \
    TAW_FAKE_GHOSTTY_TERMINALS_HEALTH_ERROR="${TAW_FAKE_GHOSTTY_TERMINALS_HEALTH_ERROR:-0}" \
    TAW_FAKE_GHOSTTY_CLOSE_TERMINAL_ERROR="${TAW_FAKE_GHOSTTY_CLOSE_TERMINAL_ERROR:-0}" \
    TAW_FAKE_GHOSTTY_CLOSE_ERROR_ONCE="${TAW_FAKE_GHOSTTY_CLOSE_ERROR_ONCE:-0}" \
    TAW_FAKE_GHOSTTY_CLOSE_ERROR_COUNT="${TAW_FAKE_GHOSTTY_CLOSE_ERROR_COUNT:-0}" \
    TAW_FAKE_GHOSTTY_UNLINK_SOURCE="${TAW_FAKE_GHOSTTY_UNLINK_SOURCE:-}" \
    TAW_FAKE_GHOSTTY_UNLINK_HOME="${TAW_FAKE_GHOSTTY_UNLINK_HOME:-}" \
    TAW_FAKE_GHOSTTY_CLOSE_ERROR_MARKER="$TEST_TMPDIR/ghostty-close-failure" \
    TAW_DASHBOARD_FAIL_DISPLAY_AT="${TAW_DASHBOARD_FAIL_DISPLAY_AT:-2}" \
    "$DASHBOARD_SCRIPT" "$@"
}

run_dashboard_status() {
  local bin="$1" home="$2" pane="$3" agent="$4"
  local state_file tmux_environment runtime_dir

  state_file="$TEST_TMPDIR/dashboard.state"
  [[ "${TAW_DASHBOARD_USE_DEFAULT_STATE:-0}" = 1 ]] && state_file=
  tmux_environment="${TAW_DASHBOARD_TMUX-/tmp}"
  runtime_dir="${TAW_DASHBOARD_RUNTIME_DIR:-}"

  TMUX="$tmux_environment" XDG_RUNTIME_DIR="$runtime_dir" \
    TMUX_PANE="$pane" HOME="$home" PATH="$bin:$PATH" \
    TAW_DASHBOARD_REAL_TMUX="$DASHBOARD_REAL_TMUX" \
    TAW_DASHBOARD_SOCKET="$DASHBOARD_SOCKET" \
    TAW_DASHBOARD_TMUX_LOG="$TEST_TMPDIR/tmux.log" \
    TAW_DASHBOARD_OSASCRIPT_LOG="$TEST_TMPDIR/osascript.log" \
    TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    TAW_AGENT_DASHBOARD_OSASCRIPT="$bin/osascript" \
    TAW_AGENT_LINK_REAL_TMUX="$DASHBOARD_REAL_TMUX" \
    TAW_AGENT_LINK_SOCKET="$DASHBOARD_SOCKET" \
    "$DASHBOARD_STATUS" start "$agent" "$pane"
}

run_dashboard_status_unlink() {
  local bin="$1" home="$2" window="$3"

  TMUX=/tmp HOME="$home" PATH="$bin:$PATH" \
    TAW_DASHBOARD_REAL_TMUX="$DASHBOARD_REAL_TMUX" \
    TAW_DASHBOARD_SOCKET="$DASHBOARD_SOCKET" \
    TAW_DASHBOARD_TMUX_LOG="$TEST_TMPDIR/tmux.log" \
    TAW_DASHBOARD_OSASCRIPT_LOG="$TEST_TMPDIR/osascript.log" \
    TAW_AGENT_DASHBOARD_STATE_FILE="$TEST_TMPDIR/dashboard.state" \
    TAW_AGENT_DASHBOARD_OSASCRIPT="$bin/osascript" \
    TAW_AGENT_LINK_REAL_TMUX="$DASHBOARD_REAL_TMUX" \
    TAW_AGENT_LINK_SOCKET="$DASHBOARD_SOCKET" \
    "$DASHBOARD_STATUS" unlink "$window"
}

assert_dashboard_file_contains() {
  local path="$1" expected="$2"

  grep -Fq -- "$expected" "$path" \
    || fail "expected $path to contain: $expected"
}

test_dashboard_namespaces_default_state_by_tmux_server() {
  local project home wrapper pane state_count state_a state_b runtime
  local socket_a socket_b

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  socket_a="portables-agent-dashboard-server-a-$$-$RANDOM"
  socket_b="portables-agent-dashboard-server-b-$$-$RANDOM"
  DASHBOARD_SOCKET="$socket_b"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  runtime="$TEST_TMPDIR/runtime"
  mkdir -p "$project" "$home/.local/bin" "$runtime"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  DASHBOARD_SOCKET="$socket_a"
  "$DASHBOARD_REAL_TMUX" -L "$socket_a" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$socket_a" display-message \
    -p -t source:work '#{pane_id}')"
  TAW_DASHBOARD_USE_DEFAULT_STATE=1 \
    TAW_DASHBOARD_RUNTIME_DIR="$runtime" \
    TAW_DASHBOARD_TMUX="$socket_a,123,0" \
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_DASHBOARD_USE_DEFAULT_STATE=1 \
    TAW_DASHBOARD_RUNTIME_DIR="$runtime" \
    TAW_DASHBOARD_TMUX= \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-a\nterminal-a' \
    run_dashboard "$wrapper" open

  state_count="$(find "$runtime" -type f \
    -name 'taw-agent-dashboard.*.state' | wc -l | tr -d ' ')"
  assert_eq 1 "$state_count" "expected one server-scoped state file"
  state_a="$(rg -l 'dashboard-window-a' "$runtime" | head -n 1)"
  assert_exists "$state_a"

  DASHBOARD_SOCKET="$socket_b"
  "$DASHBOARD_REAL_TMUX" -L "$socket_b" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$socket_b" display-message \
    -p -t source:work '#{pane_id}')"
  TAW_DASHBOARD_USE_DEFAULT_STATE=1 \
    TAW_DASHBOARD_RUNTIME_DIR="$runtime" \
    TAW_DASHBOARD_TMUX="$socket_b,123,0" \
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_DASHBOARD_USE_DEFAULT_STATE=1 \
    TAW_DASHBOARD_RUNTIME_DIR="$runtime" \
    TAW_DASHBOARD_TMUX="$socket_b,123,0" \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-b\nterminal-b' \
    run_dashboard "$wrapper" open

  state_count="$(find "$runtime" -type f \
    -name 'taw-agent-dashboard.*.state' | wc -l | tr -d ' ')"
  assert_eq 2 "$state_count" "expected independent state files per server"
  state_b="$(rg -l 'dashboard-window-b' "$runtime" | head -n 1)"
  assert_exists "$state_b"
  [[ "$state_a" != "$state_b" ]] \
    || fail "expected different tmux servers to use different state files"

  DASHBOARD_SOCKET="$socket_a"
  TAW_DASHBOARD_USE_DEFAULT_STATE=1 \
    TAW_DASHBOARD_RUNTIME_DIR="$runtime" \
    TAW_DASHBOARD_TMUX="$socket_a,123,0" \
    run_dashboard "$wrapper" sync
  DASHBOARD_SOCKET="$socket_b"
  TAW_DASHBOARD_USE_DEFAULT_STATE=1 \
    TAW_DASHBOARD_RUNTIME_DIR="$runtime" \
    TAW_DASHBOARD_TMUX="$socket_b,123,0" \
    run_dashboard "$wrapper" sync
  "$DASHBOARD_REAL_TMUX" -L "$socket_a" has-session -t source
  "$DASHBOARD_REAL_TMUX" -L "$socket_b" has-session -t source
  "$DASHBOARD_REAL_TMUX" -L "$socket_a" kill-server >/dev/null 2>&1 || true
}

test_dashboard_uses_private_views_and_does_not_reopen() {
  local project home wrapper source_window pane session linked
  local -a source_windows view_sessions
  local kind terminal source

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  for session in second third; do
    "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
      new-window -d -t source: -n "$session" -c "$project" 'sleep 300'
  done

  for session in first second third; do
    pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
      -p -t "source:$session" '#{pane_id}')"
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done

  source_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-windows \
    -t agents -F '#{window_id}' | head -n 1)"
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-1\nterminal-1\nterminal-2\nterminal-3' \
    run_dashboard "$wrapper" open

  [[ -s "$TEST_TMPDIR/dashboard.state" ]] || fail "expected dashboard state"
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" 'direction right'
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" 'direction down'
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" 'equalize_splits'

  source_windows=()
  while IFS= read -r source; do
    source_windows+=( "$source" )
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-windows \
    -t agents -F '#{window_id}')
  assert_eq 3 "${#source_windows[@]}" "expected three managed source windows"

  view_sessions=()
  while IFS=$'\t' read -r kind terminal session source; do
    [[ "$kind" = terminal ]] || continue
    view_sessions+=( "$session" )
    linked="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-windows \
      -t "=$session" -F '#{window_id}')"
    assert_eq "$source" "$linked" "expected one source window in each private view"
    assert_eq 1 "$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" show-option \
      -qv -t "$session" @taw_agent_dashboard_session)" \
      "expected private view ownership marker"
  done <"$TEST_TMPDIR/dashboard.state"
  assert_eq 3 "${#view_sessions[@]}" "expected three private view sessions"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source

  TAW_FAKE_GHOSTTY_HEALTH=0 run_dashboard "$wrapper" sync
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  for session in "${view_sessions[@]}"; do
    if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"; then
      fail "expected stale private view session to be removed: $session"
    fi
  done
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source

  if grep -Fq 'mode=build' "$TEST_TMPDIR/osascript.log"; then
    :
  else
    fail "expected Ghostty build request"
  fi
  TAW_FAKE_GHOSTTY_HEALTH=0 run_dashboard "$wrapper" sync
  assert_eq 1 "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected sync without state not to reopen Ghostty"
}

test_dashboard_restores_active_private_window() {
  local project home wrapper pane source_window session new_window active_window

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-active-window-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-43\nterminal-53' \
    run_dashboard "$wrapper" open
  source_window="$(awk -F '\t' '$1 == "terminal" { print $4 }' \
    "$TEST_TMPDIR/dashboard.state")"
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"
  new_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" new-window \
    -d -P -F '#{window_id}' -t "$session:" -n shell -c "$project" 'sleep 300')"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" select-window -t "$new_window"
  active_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t "$session:" '#{window_id}')"
  assert_eq "$new_window" "$active_window" \
    "expected the private view to switch to the new shell window"

  run_dashboard "$wrapper" sync
  active_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t "$session:" '#{window_id}')"
  assert_eq "$source_window" "$active_window" \
    "expected sync to restore the managed source window"
  assert_eq 1 "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected active-window repair not to rebuild Ghostty"
}

test_dashboard_closes_private_views_but_keeps_source_alive() {
  local project home wrapper first_window pane session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-close-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" claude
  first_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-windows \
    -t agents -F '#{window_id}')"
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-2\nterminal-4' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' "$TEST_TMPDIR/dashboard.state")"
  run_dashboard "$wrapper" close

  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"; then
    fail "expected close to remove the private view session"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
  assert_eq "$first_window" "$($DASHBOARD_REAL_TMUX -L "$DASHBOARD_SOCKET" \
    list-windows -t agents -F '#{window_id}')" \
    "expected close to preserve the managed source link"
}

test_dashboard_unlink_resolves_session_id() {
  local project home wrapper source_window pane session session_id terminal

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-unlink-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  source_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-windows \
    -t agents -F '#{window_id}')"
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-3\nterminal-5' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"
  terminal="$(awk -F '\t' '$1 == "terminal" { print $2 }' \
    "$TEST_TMPDIR/dashboard.state")"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$session" '$2 == name { print $1 }')"
  [[ -n "$session_id" ]] || fail "expected a tmux session ID for $session"

  run_dashboard "$wrapper" unlink "$session_id" "$source_window"

  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected unlink to remove the private view session"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" \
    "mode=close-terminal"
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" "target=$terminal"
}

test_dashboard_preserves_explicitly_closed_views() {
  local project home wrapper pane session session_id source_window build_count

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-closed-view-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  while IFS= read -r pane; do
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-panes -a \
    -t source -F '#{pane_id}')

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-5\nterminal-7\nterminal-8' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  source_window="$(awk -F '\t' '$1 == "terminal" { print $4; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$session" '$2 == name { print $1 }')"
  [[ -n "$session_id" ]] || fail "expected a tmux session ID for $session"

  run_dashboard "$wrapper" unlink "$session_id" "$source_window"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'exclude\t'"$source_window"
  build_count="$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")"
  run_dashboard "$wrapper" sync
  assert_eq "$build_count" "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected sync not to reopen an explicitly closed view"
  assert_eq focused "$(run_dashboard "$wrapper" toggle --print-result)"
  assert_eq "$build_count" "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected toggle not to reopen an explicitly closed view"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected the explicitly closed view session to stay closed"
  fi
  assert_eq 2 "$($DASHBOARD_REAL_TMUX -L "$DASHBOARD_SOCKET" \
    list-windows -t agents -F '#{window_id}' | wc -l | tr -d ' ')" \
    "expected source windows to remain managed"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" unlink-window \
    -t "agents:$source_window"
  run_dashboard "$wrapper" sync
  if grep -Fq $'exclude\t' "$TEST_TMPDIR/dashboard.state"; then
    fail "expected expired exclusion to be removed from dashboard state"
  fi
  assert_eq "$build_count" "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected pruning an expired exclusion not to rebuild the dashboard"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" link-window -d \
    -s "source:$source_window" -t agents:
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-6\nterminal-9\nterminal-10' \
    run_dashboard "$wrapper" sync
  assert_eq $((build_count + 1)) \
    "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected a managed source window to return after its exclusion expired"
  if ! awk -F '\t' -v source="$source_window" \
    '$1 == "terminal" && $4 == source { found = 1 } END { exit !found }' \
    "$TEST_TMPDIR/dashboard.state"; then
    fail "expected the re-managed source window to return to dashboard state"
  fi
}

test_dashboard_cleans_failed_new_view_session() {
  local project home wrapper pane session_count

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-failed-view-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_DASHBOARD_FAIL_LINK_WINDOW=1 run_dashboard "$wrapper" open; then
    fail "expected dashboard creation to fail when linking the view window fails"
  fi
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  session_count="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F '#{@taw_agent_dashboard_session}' | awk '$1 == 1 { print }')"
  [[ -z "$session_count" ]] || fail "expected failed view session to be removed"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_preserves_link_cleanup_failure() {
  local project home wrapper pane session session_id

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-link-cleanup-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_DASHBOARD_FAIL_LINK_WINDOW=1 \
    TAW_DASHBOARD_FAIL_KILL_SESSION=1 \
    run_dashboard "$wrapper" open; then
    fail "expected dashboard creation to fail when linking the view window fails"
  fi
  session="$(awk -F '\t' '$1 == "pending-session" { print $2; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  [[ -n "$session" ]] || fail "expected failed link cleanup to persist its session"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$session" '$2 == name { print $1 }')"
  [[ -n "$session_id" ]] || fail "expected a tmux session ID for $session"

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-11\nterminal-13' \
    run_dashboard "$wrapper" open
  if grep -Fq $'pending-session\t' "$TEST_TMPDIR/dashboard.state"; then
    fail "expected a retry to clear the pending session record"
  fi
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session_id" 2>/dev/null; then
    fail "expected the failed-link session to be removed on retry"
  fi
}

test_dashboard_cleans_state_persistence_failure() {
  local project home wrapper pane session_count

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-state-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_DASHBOARD_FAIL_STATE_WRITE_ONCE=1 \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-9\nterminal-11' \
    run_dashboard "$wrapper" open; then
    fail "expected dashboard creation to fail when state persistence fails"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" 'mode=close'
  session_count="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F '#{@taw_agent_dashboard_session}' | awk '$1 == 1 { print }')"
  [[ -z "$session_count" ]] || fail "expected state failure to remove private view sessions"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_tracks_window_when_persistence_cleanup_fails() {
  local project home wrapper pane pending_window

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-pending-window-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_DASHBOARD_FAIL_STATE_WRITE_ONCE=1 \
    TAW_FAKE_GHOSTTY_CLOSE_ERROR_ONCE=1 \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-18\nterminal-22' \
    run_dashboard "$wrapper" open; then
    fail "expected dashboard creation to fail when cleanup close is deferred"
  fi
  pending_window="$(awk -F '\t' '$1 == "pending" { print $2 }' \
    "$TEST_TMPDIR/dashboard.state")"
  assert_eq dashboard-window-18 "$pending_window" \
    "expected the failed cleanup window to be persisted"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" $'window\t'

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-19\nterminal-23' \
    run_dashboard "$wrapper" open
  if grep -Fq $'pending\t' "$TEST_TMPDIR/dashboard.state"; then
    fail "expected pending window cleanup to clear on retry"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'window\tdashboard-window-19'
}

test_dashboard_build_errors_close_partial_window() {
  local project home wrapper pane

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-build-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_FAKE_GHOSTTY_BUILD_ERROR=1 run_dashboard "$wrapper" open; then
    fail "expected dashboard creation to fail when the build script fails"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" \
    'on error errorMessage number errorNumber'
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" 'close window win'
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_preserves_failed_initial_cleanup() {
  local project home wrapper pane session session_id

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-initial-cleanup-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_FAKE_GHOSTTY_BUILD_ERROR=1 \
    TAW_DASHBOARD_FAIL_KILL_SESSION_ONCE=1 \
    run_dashboard "$wrapper" open; then
    fail "expected dashboard creation to fail when the build script fails"
  fi
  session="$(awk -F '\t' '$1 == "pending-session" { print $2; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  [[ -n "$session" ]] || fail "expected failed cleanup to persist its session"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$session" '$2 == name { print $1 }')"
  [[ -n "$session_id" ]] || fail "expected a tmux session ID for $session"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session_id"

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-10\nterminal-12' \
    run_dashboard "$wrapper" open
  if grep -Fq $'pending-session\t' "$TEST_TMPDIR/dashboard.state"; then
    fail "expected a retry to clear the pending session record"
  fi
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session_id" 2>/dev/null; then
    fail "expected the initial failed-cleanup session to be removed on retry"
  fi
}

test_dashboard_preserves_state_on_unlink_persistence_failure() {
  local project home wrapper pane first_session first_source session_id
  local state_dir state_file

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-unlink-state-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  state_dir="$TEST_TMPDIR/state"
  state_file="$state_dir/dashboard.state"
  mkdir -p "$project" "$home/.local/bin" "$state_dir"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  while IFS= read -r pane; do
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-panes -a \
    -t source -F '#{pane_id}')

  TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-10\nterminal-12\nterminal-13' \
    run_dashboard "$wrapper" open
  first_session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$state_file")"
  first_source="$(awk -F '\t' '$1 == "terminal" { print $4; exit }' \
    "$state_file")"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$first_session" '$2 == name { print $1 }')"
  [[ -n "$session_id" ]] || fail "expected a tmux session ID for $first_session"

  chmod u-w "$state_dir"
  if TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    run_dashboard "$wrapper" unlink "$session_id" "$first_source"; then
    chmod u+w "$state_dir"
    fail "expected unlink to fail when state persistence is unavailable"
  fi
  chmod u+w "$state_dir"
  if ! awk -F '\t' -v session="$first_session" \
    '$1 == "terminal" && $3 == session { found = 1 } END { exit !found }' \
    "$state_file"; then
    fail "expected failed unlink to preserve the prior dashboard state"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$first_session"

  TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    run_dashboard "$wrapper" unlink "$session_id" "$first_source"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$first_session" 2>/dev/null; then
    fail "expected successful unlink to remove the private view session"
  fi
  assert_dashboard_file_contains "$state_file" $'exclude\t'"$first_source"
}

test_dashboard_preserves_state_when_clear_fails() {
  local project home wrapper pane first_session first_source session_id
  local state_dir state_file

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-clear-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  state_dir="$TEST_TMPDIR/state"
  state_file="$state_dir/dashboard.state"
  mkdir -p "$project" "$home/.local/bin" "$state_dir"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-37\nterminal-46' \
    run_dashboard "$wrapper" open
  first_session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$state_file")"
  first_source="$(awk -F '\t' '$1 == "terminal" { print $4 }' \
    "$state_file")"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$first_session" '$2 == name { print $1 }')"
  [[ -n "$session_id" ]] || fail "expected a tmux session ID for $first_session"

  chmod u-w "$state_dir"
  if TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    run_dashboard "$wrapper" unlink "$session_id" "$first_source"; then
    chmod u+w "$state_dir"
    fail "expected unlink to fail when state removal is unavailable"
  fi
  chmod u+w "$state_dir"
  if ! awk -F '\t' -v session="$first_session" \
    '$1 == "terminal" && $3 == session { found = 1 } END { exit !found }' \
    "$state_file"; then
    fail "expected clear failure to preserve the prior dashboard state"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$first_session"

  TAW_AGENT_DASHBOARD_STATE_FILE="$state_file" \
    run_dashboard "$wrapper" unlink "$session_id" "$first_source"
  assert_not_exists "$state_file"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$first_session" 2>/dev/null; then
    fail "expected a successful retry to remove the private session"
  fi
}

test_dashboard_cleans_source_lookup_failure() {
  local project home wrapper pane session_count

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-source-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  while IFS= read -r pane; do
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-panes -a \
    -t source -F '#{pane_id}')

  if TAW_DASHBOARD_FAIL_DISPLAY_MESSAGE=1 run_dashboard "$wrapper" open; then
    fail "expected dashboard creation to fail when a source lookup disappears"
  fi
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  session_count="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F '#{@taw_agent_dashboard_session}' | awk '$1 == 1 { print }')"
  [[ -z "$session_count" ]] || fail "expected source lookup failure to clean prior view sessions"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_preserves_state_on_health_query_failure() {
  local project home wrapper pane session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-health-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-11\nterminal-14' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  if TAW_FAKE_GHOSTTY_HEALTH_ERROR=1 run_dashboard "$wrapper" sync; then
    fail "expected sync to report a Ghostty health query failure"
  fi
  assert_exists "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"

  TAW_FAKE_GHOSTTY_HEALTH=0 run_dashboard "$wrapper" sync
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected an explicitly missing dashboard to clean its view session"
  fi
}

test_dashboard_health_sync_does_not_launch_stopped_ghostty() {
  local project home wrapper pane session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-stopped-ghostty-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-13\nterminal-16' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  TAW_FAKE_GHOSTTY_RUNNING=0 TAW_FAKE_GHOSTTY_HEALTH=0 \
    run_dashboard "$wrapper" sync
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if grep -Fq 'launched=1' "$TEST_TMPDIR/osascript.log"; then
    fail "expected health-only sync not to launch Ghostty"
  fi
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected a stopped dashboard to clean its view session"
  fi
}

test_dashboard_preserves_state_on_session_query_failure() {
  local project home wrapper pane session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-session-query-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-query\nterminal-query' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  if TAW_DASHBOARD_FAIL_HAS_SESSION=1 run_dashboard "$wrapper" close; then
    fail "expected close to report a session query failure"
  fi
  assert_exists "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"

  run_dashboard "$wrapper" close
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected the marked view session to be removed on retry"
  fi
}

test_dashboard_preserves_state_on_close_health_query_failure() {
  local project home wrapper pane session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-close-health-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-12\nterminal-15' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  if TAW_FAKE_GHOSTTY_HEALTH_ERROR=1 run_dashboard "$wrapper" close; then
    fail "expected close to report a Ghostty health query failure"
  fi
  assert_exists "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"

  TAW_FAKE_GHOSTTY_HEALTH=0 run_dashboard "$wrapper" close
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected close after a successful health query to remove the view session"
  fi
}

test_dashboard_preserves_state_on_tmux_membership_query_failure() {
  local project home wrapper pane session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-tmux-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-13\nterminal-16' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  if TAW_DASHBOARD_FAIL_LIST_WINDOWS=1 run_dashboard "$wrapper" sync; then
    fail "expected sync to report a tmux membership query failure"
  fi
  assert_exists "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"
}

test_dashboard_rebuilds_missing_saved_view() {
  local project home wrapper pane session source_window marker source

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-missing-view-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-14\nterminal-17' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"
  source_window="$(awk -F '\t' '$1 == "terminal" { print $4 }' \
    "$TEST_TMPDIR/dashboard.state")"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" kill-session \
    -t "=$session"

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-15\nterminal-18' \
    run_dashboard "$wrapper" sync
  assert_eq 2 "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected a missing saved view to trigger a rebuild"
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"
  marker="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" show-option \
    -qv -t "$session" @taw_agent_dashboard_session)"
  source="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" show-option \
    -qv -t "$session" @taw_agent_dashboard_window_id)"
  [[ "$marker" = 1 ]] || fail "expected the rebuilt view to be dashboard-owned"
  [[ "$source" = "$source_window" ]] || \
    fail "expected the rebuilt view to retain its source window"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"
}

test_dashboard_rebuilds_missing_terminal() {
  local project home wrapper pane old_session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-missing-terminal-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  while IFS= read -r pane; do
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-panes -a \
    -t source -F '#{pane_id}')

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-18\nterminal-23\nterminal-24' \
    run_dashboard "$wrapper" open
  old_session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$TEST_TMPDIR/dashboard.state")"

  TAW_FAKE_GHOSTTY_MISSING_TERMINAL=1 \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-19\nterminal-25\nterminal-26' \
    run_dashboard "$wrapper" sync
  assert_eq 2 "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected a missing Ghostty terminal to trigger a rebuild"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'terminal\tterminal-25'
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$old_session" 2>/dev/null; then
    :
  else
    fail "expected the rebuilt dashboard to retain its private tmux session"
  fi
}

test_dashboard_preserves_state_on_terminal_health_query_failure() {
  local project home wrapper pane session old_state

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-terminal-health-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-38\nterminal-47' \
    run_dashboard "$wrapper" open
  old_state="$(<"$TEST_TMPDIR/dashboard.state")"
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  if TAW_FAKE_GHOSTTY_TERMINALS_HEALTH_ERROR=1 \
    run_dashboard "$wrapper" sync; then
    fail "expected sync to preserve state on a terminal health query failure"
  fi
  [[ "$old_state" = "$(<"$TEST_TMPDIR/dashboard.state")" ]] || \
    fail "expected terminal probe failure not to rebuild the dashboard"
  assert_eq 1 "$(grep -Fc 'mode=build' "$TEST_TMPDIR/osascript.log")" \
    "expected terminal probe failure not to create a replacement dashboard"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"
}

test_dashboard_rolls_back_when_old_window_close_fails() {
  local project home wrapper pane old_window old_session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-old-close-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:first '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-20\nterminal-27' \
    run_dashboard "$wrapper" open
  old_window="$(awk -F '\t' '$1 == "window" { print $2 }' \
    "$TEST_TMPDIR/dashboard.state")"
  old_session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:second '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_DASHBOARD_FAIL_STATE_WRITE_AT=2 \
    TAW_FAKE_GHOSTTY_CLOSE_ERROR_ONCE=1 \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-21\nterminal-28\nterminal-29' \
    run_dashboard "$wrapper" sync; then
    fail "expected rebuild to report failure closing the old dashboard"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'window\t'"$old_window"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'terminal\tterminal-27'
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=taw-agent-view-1" 2>/dev/null; then
    fail "expected the rolled-back new view session to be cleaned up"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$old_session"

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-22\nterminal-30\nterminal-31' \
    run_dashboard "$wrapper" sync
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'terminal\tterminal-31'
}

test_dashboard_tracks_obsolete_session_teardown_failures() {
  local project home wrapper pane first_session first_source second_session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-obsolete-session-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  while IFS= read -r pane; do
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-panes -a \
    -t source -F '#{pane_id}')

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-39\nterminal-48\nterminal-49' \
    run_dashboard "$wrapper" open
  first_source="$(awk -F '\t' '$1 == "terminal" { print $4; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  first_session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  second_session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state" | tail -n 1)"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" unlink-window \
    -t "agents:$first_source"

  if TAW_DASHBOARD_FAIL_KILL_SESSION_ONCE=1 \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-40\nterminal-50' \
    run_dashboard "$wrapper" sync; then
    fail "expected sync to report an obsolete-session teardown failure"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'pending-session\t'"$first_session"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$first_session"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$second_session"

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-41\nterminal-51' \
    run_dashboard "$wrapper" sync
  if grep -Fq $'pending-session\t' "$TEST_TMPDIR/dashboard.state"; then
    fail "expected a retry to clear the obsolete session record"
  fi
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$first_session" 2>/dev/null; then
    fail "expected the obsolete private session to be removed on retry"
  fi
}

test_dashboard_preserves_state_when_view_teardown_fails() {
  local project home wrapper pane session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-teardown-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-23\nterminal-32' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  if TAW_DASHBOARD_FAIL_KILL_SESSION=1 run_dashboard "$wrapper" close; then
    fail "expected close to report a private-session teardown failure"
  fi
  assert_exists "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"

  run_dashboard "$wrapper" close
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected a successful retry to remove the private session"
  fi
}

test_dashboard_rechecks_membership_after_initial_state_write() {
  local project home wrapper pane source_window session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-membership-race-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  ln -s "$DASHBOARD_STATUS" "$home/.local/bin/taw-agent-status"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  source_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-windows \
    -t agents -F '#{window_id}')"
  session="taw-agent-view-$(printf '%s' "$source_window" | tr -d '@')"

  TAW_FAKE_GHOSTTY_UNLINK_HOME="$home" \
    TAW_FAKE_GHOSTTY_UNLINK_SOURCE="$source_window" \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-33\nterminal-40' \
    run_dashboard "$wrapper" open
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$session" 2>/dev/null; then
    fail "expected the raced unlink to remove the private view session"
  fi
}

test_dashboard_preserves_state_when_rebuild_fails() {
  local project home wrapper pane first_session second_session old_state close_count

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-rebuild-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  while IFS= read -r pane; do
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-panes -a \
    -t source -F '#{pane_id}')

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-16\nterminal-19\nterminal-20' \
    run_dashboard "$wrapper" open
  first_session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  second_session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$TEST_TMPDIR/dashboard.state" | tail -n 1)"
  old_state="$(<"$TEST_TMPDIR/dashboard.state")"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n third -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:third '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_DASHBOARD_FAIL_DISPLAY_MESSAGE=1 TAW_DASHBOARD_FAIL_DISPLAY_AT=3 \
    run_dashboard "$wrapper" sync; then
    fail "expected rebuild to fail when the new source disappears"
  fi
  [[ "$old_state" = "$(<"$TEST_TMPDIR/dashboard.state")" ]] || \
    fail "expected failed rebuild to preserve the prior state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$first_session"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$second_session"
  close_count="$(grep -Fc 'mode=close' "$TEST_TMPDIR/osascript.log" || true)"
  assert_eq 0 "$close_count" \
    "expected failed rebuild not to close the prior dashboard"
}

test_dashboard_preserves_old_state_when_cleanup_is_deferred() {
  local project home wrapper pane old_window old_session old_source new_source
  local pending_session pending_window

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-deferred-cleanup-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:first '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-16\nterminal-19' \
    run_dashboard "$wrapper" open
  old_window="$(awk -F '\t' '$1 == "window" { print $2 }' \
    "$TEST_TMPDIR/dashboard.state")"
  old_session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  old_source="$(awk -F '\t' '$1 == "terminal" { print $4; exit }' \
    "$TEST_TMPDIR/dashboard.state")"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:second '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  new_source="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" \
    list-windows -t agents -F '#{window_id}' \
    | awk -v old="$old_source" '$0 != old { print; exit }')"

  if TAW_DASHBOARD_FAIL_STATE_WRITE_ONCE=1 \
    TAW_DASHBOARD_FAIL_KILL_SESSION=1 \
    TAW_FAKE_GHOSTTY_CLOSE_ERROR_ONCE=1 \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-17\nterminal-21\nterminal-22' \
    run_dashboard "$wrapper" sync; then
    fail "expected rebuild to fail when replacement state persistence fails"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'window\t'"$old_window"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'terminal\tterminal-19'
  pending_session="$(awk -F '\t' '$1 == "pending-session" { print $2; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  [[ -n "$pending_session" ]] \
    || fail "expected deferred replacement cleanup to persist its session"
  pending_window="$(awk -F '\t' '$1 == "pending" { print $2; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  assert_eq dashboard-window-17 "$pending_window" \
    "expected deferred replacement cleanup to persist its window"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$pending_session"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$old_session"
  if grep -Fq $'window\tdashboard-window-17' \
    "$TEST_TMPDIR/dashboard.state"; then
    fail "expected replacement state not to replace the old dashboard state"
  fi

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" unlink-window \
    -t "agents:$new_source"
  run_dashboard "$wrapper" sync
  if grep -Fq $'pending-session\t' "$TEST_TMPDIR/dashboard.state"; then
    fail "expected deferred cleanup to clear on retry"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$old_session"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$pending_session" 2>/dev/null; then
    fail "expected the replacement session to be removed on retry"
  fi
}

test_dashboard_tracks_replacement_when_rollback_close_fails() {
  local project home wrapper pane old_window old_session

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-rollback-close-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:first '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-34\nterminal-41' \
    run_dashboard "$wrapper" open
  old_window="$(awk -F '\t' '$1 == "window" { print $2 }' \
    "$TEST_TMPDIR/dashboard.state")"
  old_session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:second '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex

  if TAW_FAKE_GHOSTTY_CLOSE_ERROR_COUNT=2 \
    TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-35\nterminal-42\nterminal-43' \
    run_dashboard "$wrapper" sync; then
    fail "expected rebuild to fail when both dashboard closes fail"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'window\t'"$old_window"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'pending\tdashboard-window-35'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$old_session"

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-36\nterminal-44\nterminal-45' \
    run_dashboard "$wrapper" sync
  if grep -Fq $'pending\t' "$TEST_TMPDIR/dashboard.state"; then
    fail "expected a successful retry to clear the pending dashboard window"
  fi
}

test_dashboard_preserves_state_when_close_terminal_fails() {
  local project home wrapper pane first_session first_source session_id

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-close-terminal-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n first -c "$project" 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-window -d -t source: -n second -c "$project" 'sleep 300'
  while IFS= read -r pane; do
    run_dashboard_status "$wrapper" "$home" "$pane" codex
  done < <("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-panes -a \
    -t source -F '#{pane_id}')

  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-17\nterminal-21\nterminal-22' \
    run_dashboard "$wrapper" open
  first_session="$(awk -F '\t' '$1 == "terminal" { print $3; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  first_source="$(awk -F '\t' '$1 == "terminal" { print $4; exit }' \
    "$TEST_TMPDIR/dashboard.state")"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$first_session" '$2 == name { print $1 }')"
  [[ -n "$session_id" ]] || fail "expected a tmux session ID for $first_session"

  if TAW_FAKE_GHOSTTY_CLOSE_TERMINAL_ERROR=1 \
    run_dashboard "$wrapper" unlink "$session_id" "$first_source"; then
    fail "expected unlink to report a close-terminal failure"
  fi
  if grep -Fq $'exclude\t'"$first_source" "$TEST_TMPDIR/dashboard.state"; then
    fail "expected close-terminal failure to preserve the source record"
  fi
  if ! awk -F '\t' -v session="$first_session" \
    '$1 == "terminal" && $3 == session { found = 1 } END { exit !found }' \
    "$TEST_TMPDIR/dashboard.state"; then
    fail "expected close-terminal failure to preserve dashboard state"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$first_session"

  run_dashboard "$wrapper" unlink "$session_id" "$first_source"
  if awk -F '\t' -v session="$first_session" \
    '$1 == "terminal" && $3 == session { found = 1 } END { exit !found }' \
    "$TEST_TMPDIR/dashboard.state"; then
    fail "expected successful unlink to remove the source record"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'exclude\t'"$first_source"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$first_session" 2>/dev/null; then
    fail "expected successful unlink to remove the private view session"
  fi
}

test_dashboard_tracks_unlinked_session_teardown_failures() {
  local project home wrapper pane first_session first_source session_id

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-unlink-teardown-failure-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" codex
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-42\nterminal-52' \
    run_dashboard "$wrapper" open
  first_session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"
  first_source="$(awk -F '\t' '$1 == "terminal" { print $4 }' \
    "$TEST_TMPDIR/dashboard.state")"
  session_id="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-sessions \
    -F $'#{session_id}\t#{session_name}' \
    | awk -F '\t' -v name="$first_session" '$2 == name { print $1 }')"

  if TAW_DASHBOARD_FAIL_KILL_SESSION=1 \
    run_dashboard "$wrapper" unlink "$session_id" "$first_source"; then
    fail "expected unlink to report a private-session teardown failure"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" \
    $'pending-session\t'"$first_session"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$first_session"

  run_dashboard "$wrapper" sync
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session \
    -t "=$first_session" 2>/dev/null; then
    fail "expected the unlinked private session to be removed on retry"
  fi
}

test_agent_unlink_syncs_dashboard() {
  local project home wrapper source_window pane session
  local attempt

  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 0
  DASHBOARD_SOCKET="portables-agent-dashboard-agent-unlink-$$-$RANDOM"
  trap cleanup_dashboard_server EXIT
  project="$TEST_TMPDIR/project"
  home="$TEST_TMPDIR/home"
  mkdir -p "$project" "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  wrapper="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/tmux-wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/tmux-wrapper" >/dev/null
  : >"$TEST_TMPDIR/tmux.log"
  : >"$TEST_TMPDIR/osascript.log"

  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source -n work -c "$project" 'sleep 300'
  pane="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" display-message \
    -p -t source:work '#{pane_id}')"
  run_dashboard_status "$wrapper" "$home" "$pane" claude
  source_window="$("$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" list-windows \
    -t agents -F '#{window_id}')"
  TAW_FAKE_GHOSTTY_BUILD=$'dashboard-window-4\nterminal-6' \
    run_dashboard "$wrapper" open
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' \
    "$TEST_TMPDIR/dashboard.state")"

  run_dashboard_status_unlink "$wrapper" "$home" "$source_window"

  for ((attempt = 0; attempt < 100; attempt++)); do
    [[ ! -e "$TEST_TMPDIR/dashboard.state" ]] && break
    sleep 0.05
  done
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"; then
    fail "expected agent unlink to remove the private view session"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

dashboard_lock_process_tree() {
  local pid="$1" child
  printf '%s\n' "$pid"
  for child in $(ps -axo pid=,ppid= | awk -v parent="$pid" '$2 == parent { print $1 }'); do
    dashboard_lock_process_tree "$child"
  done
}

dashboard_lock_kill_tree() {
  local pid
  local -a pids
  pids=()
  while IFS= read -r pid; do pids+=( "$pid" ); done < <(dashboard_lock_process_tree "$1")
  for pid in "${pids[@]}"; do kill -KILL "$pid" 2>/dev/null || true; done
}

dashboard_lock_wait_file() {
  local file="$1" attempt
  for ((attempt = 0; attempt < 100; attempt++)); do
    [[ -e "$file" ]] && return 0
    sleep 0.05
  done
  fail "timed out waiting for $file"
}

dashboard_lock_wait_for_utility() {
  local waiter="$1" attempt pid previous=
  for ((attempt = 0; attempt < 50; attempt++)); do
    kill -0 "$waiter" 2>/dev/null || break
    # Snapshot names and ancestry together. Short-lived setup processes can exit between ps calls.
    pid="$(ps -axo pid=,ppid=,comm= | awk -v waiter="$waiter" '
      { parent[$1] = $2 }
      $3 ~ /(^|\/)(lockf|flock|perl[0-9.]*)$/ { utility[$1] = 1 }
      END {
        for (child in utility) {
          for (p = child; p > 1; p = parent[p]) {
            if (parent[p] == waiter) { print child; exit }
          }
        }
      }
    ')" || return 1
    # The nonblocking lockf probe may briefly precede the actual waiter.
    if [[ -n "$pid" && "$pid" == "$previous" ]]; then
      printf '%s\n' "$pid"
      return 0
    fi
    previous="$pid"
    sleep 0.03
  done
  fail "expected a waiting lock utility under process $waiter"
}

cleanup_dashboard_lock_test() {
  local pid
  for pid in "${DASHBOARD_LOCK_TEST_PIDS[@]}"; do
    dashboard_lock_kill_tree "$pid"
    wait "$pid" 2>/dev/null || true
  done
  cleanup_dashboard_server
}

setup_dashboard_lock_test() {
  DASHBOARD_REAL_TMUX="$(command -v tmux || true)"
  [[ -n "$DASHBOARD_REAL_TMUX" ]] || return 1
  DASHBOARD_SOCKET="portables-dashboard-lock-$$-$RANDOM"
  DASHBOARD_LOCK_TEST_PIDS=()
  trap cleanup_dashboard_lock_test EXIT
  DASHBOARD_LOCK_WRAPPER="$(make_dashboard_tmux_wrapper "$TEST_TMPDIR/wrapper")"
  make_dashboard_osascript "$TEST_TMPDIR/wrapper" >/dev/null
  : >"$TEST_TMPDIR/osascript.log"
  : >"$TEST_TMPDIR/tmux.log"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" -f /dev/null \
    new-session -d -s source 'sleep 300'
  printf 'window\told-window\nterminal\told-terminal\tview\t@0\n' \
    >"$TEST_TMPDIR/dashboard.state"
}

test_dashboard_lock_recovers_after_termination() {
  local holder next
  setup_dashboard_lock_test || return 0
  TAW_FAKE_GHOSTTY_HEALTH_GATE="$TEST_TMPDIR/holder" \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus >/dev/null 2>&1 &
  holder=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$holder" )
  dashboard_lock_wait_file "$TEST_TMPDIR/holder.entered"
  dashboard_lock_kill_tree "$holder"
  wait "$holder" 2>/dev/null || true
  DASHBOARD_LOCK_TEST_PIDS=()
  (run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus && : >"$TEST_TMPDIR/done") &
  next=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$next" )
  dashboard_lock_wait_file "$TEST_TMPDIR/done"
  wait "$next"
  DASHBOARD_LOCK_TEST_PIDS=()
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_lock_cancelled_waiter_and_surviving_child() {
  local holder waiter next child holder_pid acquisition status=0
  setup_dashboard_lock_test || return 0
  TAW_FAKE_GHOSTTY_HEALTH_GATE="$TEST_TMPDIR/holder" \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus >/dev/null 2>&1 &
  holder=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$holder" )
  dashboard_lock_wait_file "$TEST_TMPDIR/holder.entered"
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus >/dev/null 2>&1 &
  waiter=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$waiter" )
  acquisition="$(dashboard_lock_wait_for_utility "$waiter")"
  kill -TERM "$acquisition"
  wait "$waiter" 2>/dev/null || status=$?
  [[ "$status" -ne 0 ]] || fail "cancelled acquisition must not report success"
  DASHBOARD_LOCK_TEST_PIDS=( "$holder" )
  holder_pid="$(ps -axo pid=,ppid= | awk -v parent="$holder" '$2 == parent { print $1; exit }')"
  [[ -n "$holder_pid" ]] || fail "expected a controller process"
  for child in $(ps -axo pid=,ppid= | awk -v parent="$holder_pid" '$2 == parent { print $1 }'); do
    DASHBOARD_LOCK_TEST_PIDS+=( "$child" )
  done
  kill -KILL "$holder_pid"
  wait "$holder" 2>/dev/null || true
  (run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus && : >"$TEST_TMPDIR/done") &
  next=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$next" )
  dashboard_lock_wait_for_utility "$next" >/dev/null
  assert_not_exists "$TEST_TMPDIR/done"
  assert_eq 1 "$(awk '/^mode=health$/ { count++ } END { print count+0 }' "$TEST_TMPDIR/osascript.log")" \
    "a waiter must not enter the protected operation"
  : >"$TEST_TMPDIR/holder.release"
  dashboard_lock_wait_file "$TEST_TMPDIR/done"
  wait "$next"
  DASHBOARD_LOCK_TEST_PIDS=()
}

test_dashboard_lock_independent_state_files() {
  local holder next
  setup_dashboard_lock_test || return 0
  cp "$TEST_TMPDIR/dashboard.state" "$TEST_TMPDIR/other.state"
  TAW_FAKE_GHOSTTY_HEALTH_GATE="$TEST_TMPDIR/holder" \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus >/dev/null 2>&1 &
  holder=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$holder" )
  dashboard_lock_wait_file "$TEST_TMPDIR/holder.entered"
  (TAW_AGENT_DASHBOARD_STATE_FILE="$TEST_TMPDIR/other.state" \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus && : >"$TEST_TMPDIR/done") &
  next=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$next" )
  dashboard_lock_wait_file "$TEST_TMPDIR/done"
  wait "$next"
  : >"$TEST_TMPDIR/holder.release"
  wait "$holder"
  DASHBOARD_LOCK_TEST_PIDS=()
}

test_dashboard_lock_failure_does_not_run_operation() {
  local status=0
  setup_dashboard_lock_test || return 0
  mkdir "$TEST_TMPDIR/dashboard.state.lock"
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus >/dev/null 2>&1 || status=$?
  [[ "$status" -ne 0 ]] || fail "expected lock acquisition failure"
  [[ ! -s "$TEST_TMPDIR/osascript.log" ]] || fail "failed locking must not run operations"
}

test_dashboard_lock_timeout_and_abandoned_holder() {
  local holder status=0
  setup_dashboard_lock_test || return 0
  (
    TAW_FAKE_GHOSTTY_HEALTH_GATE="$TEST_TMPDIR/holder" \
      run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus
    : >"$TEST_TMPDIR/finished"
  ) &
  holder=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$holder" )
  dashboard_lock_wait_file "$TEST_TMPDIR/holder.entered"
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus 2>"$TEST_TMPDIR/error" || status=$?
  [[ "$status" -ne 0 ]] || fail "expected the queued request to time out"
  assert_dashboard_file_contains "$TEST_TMPDIR/error" 'could not acquire dashboard lock'
  assert_not_exists "$TEST_TMPDIR/finished"
  assert_eq 1 "$(grep -c '^mode=health$' "$TEST_TMPDIR/osascript.log")"

  # Simulate test cleanup removing the gate before it can be released.
  mv "$TEST_TMPDIR/holder.entered" "$TEST_TMPDIR/removed"
  dashboard_lock_wait_file "$TEST_TMPDIR/finished"
  wait "$holder"
  DASHBOARD_LOCK_TEST_PIDS=()
  assert_eq 0 "$(grep -c '^mode=focus$' "$TEST_TMPDIR/osascript.log")" "abandoned focus ran"
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" 'mode=focus'
}

test_dashboard_queued_toggles_recheck_state() {
  local first second
  setup_dashboard_toggle_test || return 0
  TAW_FAKE_GHOSTTY_HEALTH_GATE="$TEST_TMPDIR/holder" \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle >/dev/null 2>&1 &
  first=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$first" )
  dashboard_lock_wait_file "$TEST_TMPDIR/holder.entered"
  (TAW_FAKE_GHOSTTY_BUILD=$'new-window\nnew-terminal' \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle && : >"$TEST_TMPDIR/done") &
  second=$!
  DASHBOARD_LOCK_TEST_PIDS+=( "$second" )
  sleep 0.1
  assert_eq 1 "$(awk '/^mode=health$/ { count++ } END { print count+0 }' "$TEST_TMPDIR/osascript.log")" \
    "queued toggles must check state only after acquiring the lock"
  : >"$TEST_TMPDIR/holder.release"
  dashboard_lock_wait_file "$TEST_TMPDIR/done"
  wait "$first"
  wait "$second"
  DASHBOARD_LOCK_TEST_PIDS=()
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" $'window\told-window'
  assert_eq 2 "$(awk '/^mode=focus$/ { count++ } END { print count+0 }' "$TEST_TMPDIR/osascript.log")" \
    "queued toggles must focus the existing dashboard"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_toggle_reports_successful_result() {
  local result status=0
  setup_dashboard_toggle_test || return 0
  result="$(run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result)"
  assert_eq focused "$result" "expected a successful focus result"
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" close
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" kill-session -t agents
  result="$(run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result 2>/dev/null)" || status=$?
  [[ "$status" -ne 0 ]] || fail "expected no-agent toggle to fail"
  assert_eq '' "$result" "failed toggles must not report success"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" new-session -d -s agents 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" link-window -k -s source:0 -t agents:0
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" set-option -t agents @taw_agent_link_session 1
  result="$(TAW_FAKE_GHOSTTY_BUILD=$'new-window\nnew-terminal' \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result)"
  assert_eq opened "$result" "expected a successful open result"
  result="$(run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle)"
  assert_eq '' "$result" "ordinary toggles must remain quiet"
}

test_dashboard_workspace_routing_requires_successful_result() {
  local line capture=0 outcome
  local script="$TEST_TMPDIR/launch.bash" home="$TEST_TMPDIR/home"
  mkdir -p "$home/.local/bin" "$TEST_TMPDIR/bin"
  : >"$script"
  while IFS= read -r line; do
    if [[ "$line" = "cmd-alt-space = '''exec-and-forget" ]]; then
      capture=1
      continue
    fi
    if [[ "$capture" = 1 ]]; then
      [[ "$line" = "'''" ]] && break
      printf '%s\n' "$line" >>"$script"
    fi
  done <"$REPO_ROOT/home/.config/aerospace/aerospace.toml"
  [[ -s "$script" ]] || fail "expected a direct AeroSpace launcher"
  cat >"$home/.local/bin/taw-agent-dashboard" <<'EOF'
#!/usr/bin/env bash
[[ "$*" = 'toggle --print-result' ]] || exit 2
[[ "$TEST_OUTCOME" != failure ]] || exit 1
printf '%s\n' "$TEST_OUTCOME"
EOF
  cat >"$TEST_TMPDIR/bin/aerospace" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$TEST_ROUTING_LOG"
EOF
  chmod +x "$home/.local/bin/taw-agent-dashboard" "$TEST_TMPDIR/bin/aerospace"
  for outcome in opened focused closed failure; do
    : >"$TEST_TMPDIR/routing.log"
    HOME="$home" PATH="$TEST_TMPDIR/bin:$PATH" TEST_OUTCOME="$outcome" \
      TEST_ROUTING_LOG="$TEST_TMPDIR/routing.log" bash "$script"
    if [[ "$outcome" = opened || "$outcome" = focused ]]; then
      assert_file_contents "$TEST_TMPDIR/routing.log" $'move-node-to-workspace A\nworkspace A'
    else
      [[ ! -s "$TEST_TMPDIR/routing.log" ]] || fail "$outcome must not move another window"
    fi
  done
}

setup_dashboard_toggle_test() {
  setup_dashboard_lock_test || return 1
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" new-session -d -s agents 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" link-window -k -s source:0 -t agents:0
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" set-option -t agents @taw_agent_link_session 1
  rm "$TEST_TMPDIR/dashboard.state"
  TAW_FAKE_GHOSTTY_BUILD=$'old-window\nold-terminal' run_dashboard "$DASHBOARD_LOCK_WRAPPER" open
  : >"$TEST_TMPDIR/osascript.log"
  : >"$TEST_TMPDIR/tmux.log"
}

test_dashboard_toggle_reconciles_missing_contents() {
  local result session problem
  setup_dashboard_toggle_test || return 0
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' "$TEST_TMPDIR/dashboard.state")"
  for problem in terminal session; do
    if [[ "$problem" = session ]]; then
      "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" kill-session -t "=$session"
    fi
    result="$(TAW_FAKE_GHOSTTY_MISSING_TERMINAL="$([[ "$problem" = terminal ]] && printf 1 || printf 0)" \
      TAW_FAKE_GHOSTTY_BUILD="$problem-window"$'\n'"$problem-terminal" \
      run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result)"
    assert_eq focused "$result"
    assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" $'window\t'"$problem-window"
    assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" "target=$problem-window"
    "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"
    "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
  done
  assert_eq 2 "$(grep -c '^mode=build$' "$TEST_TMPDIR/osascript.log")"
}

test_dashboard_default_toggle_and_argument_validation() {
  local result status
  setup_dashboard_toggle_test || return 0
  result="$(run_dashboard "$DASHBOARD_LOCK_WRAPPER")"
  assert_eq '' "$result" "the default focus must remain quiet"
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" close
  result="$(TAW_FAKE_GHOSTTY_BUILD=$'new-window\nnew-terminal' run_dashboard "$DASHBOARD_LOCK_WRAPPER")"
  assert_eq '' "$result" "the default open must remain quiet"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" $'window\tnew-window'
  status=0
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle unexpected >/dev/null 2>&1 || status=$?
  assert_eq 2 "$status"
  status=0
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" --print-result >/dev/null 2>&1 || status=$?
  assert_eq 2 "$status"
}

test_dashboard_repeated_toggles_preserve_window_and_sessions() {
  local result attempt original_state session
  setup_dashboard_toggle_test || return 0
  original_state="$(cat "$TEST_TMPDIR/dashboard.state")"
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' "$TEST_TMPDIR/dashboard.state")"
  for attempt in 1 2; do
    result="$(run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result)"
    assert_eq focused "$result"
    assert_eq "$original_state" "$(cat "$TEST_TMPDIR/dashboard.state")"
    "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"
  done
  if grep -Eq '^mode=(build|close)$' "$TEST_TMPDIR/osascript.log" \
    || grep -Eq '^(kill-session|new-session) ' "$TEST_TMPDIR/tmux.log"; then
    fail "repeated toggles must retain the existing window and sessions"
  fi
  run_dashboard "$DASHBOARD_LOCK_WRAPPER" close
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"; then
    fail "explicit close must remove the private view session"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_open_preserves_state_on_health_failure() {
  local original_state session
  setup_dashboard_toggle_test || return 0
  original_state="$(cat "$TEST_TMPDIR/dashboard.state")"
  session="$(awk -F '\t' '$1 == "terminal" { print $3 }' "$TEST_TMPDIR/dashboard.state")"

  if TAW_FAKE_GHOSTTY_HEALTH_ERROR=1 run_dashboard "$DASHBOARD_LOCK_WRAPPER" open; then
    fail "expected open to report a Ghostty health query failure"
  fi
  assert_dashboard_file_contains "$TEST_TMPDIR/osascript.log" 'mode=health'
  assert_eq "$original_state" "$(cat "$TEST_TMPDIR/dashboard.state")"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t "=$session"
  if grep -q '^kill-session' "$TEST_TMPDIR/tmux.log" \
    || grep -q '^mode=build$' "$TEST_TMPDIR/osascript.log"; then
    fail "failed health query must not tear down or rebuild the dashboard"
  fi
}

test_dashboard_toggle_preserves_state_on_health_or_focus_failure() {
  local result status failure original_state health_error terminal_error focus_error focus_result
  setup_dashboard_toggle_test || return 0
  original_state="$(cat "$TEST_TMPDIR/dashboard.state")"
  for failure in health terminals focus missing-window; do
    health_error=0 terminal_error=0 focus_error=0 focus_result=1 status=0
    case "$failure" in
      health) health_error=1 ;;
      terminals) terminal_error=1 ;;
      focus) focus_error=1 ;;
      missing-window) focus_result=0 ;;
    esac
    result="$(TAW_FAKE_GHOSTTY_HEALTH_ERROR="$health_error" \
      TAW_FAKE_GHOSTTY_TERMINALS_HEALTH_ERROR="$terminal_error" \
      TAW_FAKE_GHOSTTY_FOCUS_ERROR="$focus_error" TAW_FAKE_GHOSTTY_FOCUS_RESULT="$focus_result" \
      run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result 2>/dev/null)" || status=$?
    [[ "$status" -ne 0 ]] || fail "$failure must fail the toggle"
    assert_eq '' "$result" "failed toggles must not report success"
    assert_eq "$original_state" "$(cat "$TEST_TMPDIR/dashboard.state")"
  done
  if grep -Eq '^mode=(build|close)$' "$TEST_TMPDIR/osascript.log"; then
    fail "failed health or focus must not rebuild or close the dashboard"
  fi
}

test_dashboard_toggle_recovers_missing_window() {
  local result
  setup_dashboard_lock_test || return 0
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" new-session -d -s agents 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" link-window -k -s source:0 -t agents:0
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" set-option -t agents @taw_agent_link_session 1
  result="$(TAW_FAKE_GHOSTTY_MISSING_WINDOW=old-window \
    TAW_FAKE_GHOSTTY_BUILD=$'new-window\nnew-terminal' \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result)"
  assert_eq opened "$result"
  assert_dashboard_file_contains "$TEST_TMPDIR/dashboard.state" $'window\tnew-window'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_discovers_agents_without_utf8_locale() {
  local result
  setup_dashboard_lock_test || return 0
  rm "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" new-session -d -s agents 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" link-window -k -s source:0 -t agents:0
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" set-option -t agents @taw_agent_link_session 1
  result="$(LANG=C LC_ALL=C LC_CTYPE=C TAW_FAKE_GHOSTTY_BUILD=$'new-window\nnew-terminal' \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" toggle --print-result)"
  assert_eq opened "$result" "expected agent discovery and view creation in an ASCII locale"
  LANG=C LC_ALL=C LC_CTYPE=C run_dashboard "$DASHBOARD_LOCK_WRAPPER" close
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_dashboard_zsh_runs_bash_command() {
  local home="$TEST_TMPDIR/home" entry="$TEST_TMPDIR/zsh-entry"
  command -v zsh >/dev/null 2>&1 || return 0
  setup_dashboard_lock_test || return 0
  mkdir -p "$home/.local/bin"
  ln -s "$DASHBOARD_SCRIPT" "$home/.local/bin/taw-agent-dashboard"
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" new-session -d -s view 'sleep 300'
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" set-option -t view @taw_agent_dashboard_session 1
  cat >"$entry" <<'EOF'
#!/usr/bin/env zsh
path=( "$HOME/.local/bin" $path )
for attempt in 1 2; do
  taw-agent-dashboard "$@" || exit $?
  [[ ! -o nounset ]] || exit 70
  (( ${+functions[cleanup_pending_sessions]} == 0 )) || exit 71
done
print -r -- 'shell preserved'
EOF
  chmod +x "$entry"
  assert_eq 'shell preserved' "$(HOME="$home" DASHBOARD_SCRIPT="$entry" \
    run_dashboard "$DASHBOARD_LOCK_WRAPPER" close)"
  assert_not_exists "$TEST_TMPDIR/dashboard.state"
  if "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t view; then
    fail "dashboard close must remove the private view"
  fi
  "$DASHBOARD_REAL_TMUX" -L "$DASHBOARD_SOCKET" has-session -t source
}

test_case "agent dashboard: toggle reconciles missing dashboard contents" test_dashboard_toggle_reconciles_missing_contents
test_case "agent dashboard: default toggle preserves argument validation" test_dashboard_default_toggle_and_argument_validation
test_case "agent dashboard: Zsh runs Bash command" test_dashboard_zsh_runs_bash_command
test_case "agent dashboard: discovers agents without UTF-8 locale" test_dashboard_discovers_agents_without_utf8_locale
test_case "agent dashboard: repeated toggles retain window and sessions" test_dashboard_repeated_toggles_preserve_window_and_sessions
test_case "agent dashboard: open preserves state on health failure" test_dashboard_open_preserves_state_on_health_failure
test_case "agent dashboard: toggle preserves state on health or focus failure" test_dashboard_toggle_preserves_state_on_health_or_focus_failure
test_case "agent dashboard: toggle recovers a missing window" test_dashboard_toggle_recovers_missing_window
test_case "agent dashboard: workspace routing requires successful open or focus" test_dashboard_workspace_routing_requires_successful_result
test_case "agent dashboard: toggle reports only successful outcomes" test_dashboard_toggle_reports_successful_result

test_dashboard_legacy_darwin_lockf_preserves_children() {
  local legacy="$TEST_TMPDIR/legacy-lockf" log="$TEST_TMPDIR/legacy-lockf.log"
  [[ "$(uname -s)" = Darwin ]] || return 0
  cat >"$legacy" <<'EOF'
#!/usr/bin/env bash
[[ "$*" = '-s -t 0 9' ]] || exit 1
printf 'descriptor unsupported\n' >>"$TAW_LEGACY_LOCKF_LOG"
exit 64
EOF
  chmod +x "$legacy"
  TAW_AGENT_DASHBOARD_LOCKF="$legacy" TAW_LEGACY_LOCKF_LOG="$log" \
    test_dashboard_lock_cancelled_waiter_and_surviving_child
  assert_dashboard_file_contains "$log" 'descriptor unsupported'
}

test_dashboard_darwin_lockf_failure_has_no_fallback() {
  local utility="$TEST_TMPDIR/failing-lockf" status=0
  [[ "$(uname -s)" = Darwin ]] || return 0
  setup_dashboard_lock_test || return 0
  printf '#!/usr/bin/env bash\nexit 73\n' >"$utility"
  chmod +x "$utility"
  TAW_AGENT_DASHBOARD_LOCKF="$utility" run_dashboard "$DASHBOARD_LOCK_WRAPPER" focus \
    >/dev/null 2>&1 || status=$?
  assert_eq 73 "$status"
  [[ ! -s "$TEST_TMPDIR/osascript.log" ]] || fail 'lock failure must not run the operation'
}

test_case "agent dashboard: legacy Darwin lockf preserves surviving children" test_dashboard_legacy_darwin_lockf_preserves_children
test_case "agent dashboard: Darwin lockf errors do not fall back" test_dashboard_darwin_lockf_failure_has_no_fallback
test_case "agent dashboard: lock recovers after forced termination" test_dashboard_lock_recovers_after_termination
test_case "agent dashboard: lock cancellation preserves surviving operations" test_dashboard_lock_cancelled_waiter_and_surviving_child
test_case "agent dashboard: lock failure performs no operation" test_dashboard_lock_failure_does_not_run_operation
test_case "agent dashboard: lock times out and abandoned holder exits" test_dashboard_lock_timeout_and_abandoned_holder
test_case "agent dashboard: locks independent state files separately" test_dashboard_lock_independent_state_files
test_case "agent dashboard: queued toggles recheck state under lock" test_dashboard_queued_toggles_recheck_state

test_case "agent dashboard: namespaces state by tmux server" \
  test_dashboard_namespaces_default_state_by_tmux_server
test_case "agent dashboard: private views and no reopen" \
  test_dashboard_uses_private_views_and_does_not_reopen
test_case "agent dashboard: restores active private windows" \
  test_dashboard_restores_active_private_window
test_case "agent dashboard: close preserves source" \
  test_dashboard_closes_private_views_but_keeps_source_alive
test_case "agent dashboard: unlink resolves session IDs" \
  test_dashboard_unlink_resolves_session_id
test_case "agent dashboard: preserves explicitly closed views" \
  test_dashboard_preserves_explicitly_closed_views
test_case "agent dashboard: cleans failed view sessions" \
  test_dashboard_cleans_failed_new_view_session
test_case "agent dashboard: preserves link cleanup failure" \
  test_dashboard_preserves_link_cleanup_failure
test_case "agent dashboard: cleans state persistence failures" \
  test_dashboard_cleans_state_persistence_failure
test_case "agent dashboard: tracks pending windows after cleanup failures" \
  test_dashboard_tracks_window_when_persistence_cleanup_fails
test_case "agent dashboard: build errors close partial windows" \
  test_dashboard_build_errors_close_partial_window
test_case "agent dashboard: preserves failed initial cleanup" \
  test_dashboard_preserves_failed_initial_cleanup
test_case "agent dashboard: preserves state on unlink persistence failure" \
  test_dashboard_preserves_state_on_unlink_persistence_failure
test_case "agent dashboard: preserves state when clear fails" \
  test_dashboard_preserves_state_when_clear_fails
test_case "agent dashboard: cleans source lookup failures" \
  test_dashboard_cleans_source_lookup_failure
test_case "agent dashboard: preserves state on health query failure" \
  test_dashboard_preserves_state_on_health_query_failure
test_case "agent dashboard: health sync does not launch stopped Ghostty" \
  test_dashboard_health_sync_does_not_launch_stopped_ghostty
test_case "agent dashboard: preserves state on session query failure" \
  test_dashboard_preserves_state_on_session_query_failure
test_case "agent dashboard: preserves state on close health query failure" \
  test_dashboard_preserves_state_on_close_health_query_failure
test_case "agent dashboard: preserves state on tmux query failure" \
  test_dashboard_preserves_state_on_tmux_membership_query_failure
test_case "agent dashboard: rebuilds missing saved views" \
  test_dashboard_rebuilds_missing_saved_view
test_case "agent dashboard: rebuilds missing terminals" \
  test_dashboard_rebuilds_missing_terminal
test_case "agent dashboard: preserves state on terminal probe failures" \
  test_dashboard_preserves_state_on_terminal_health_query_failure
test_case "agent dashboard: rolls back old-window close failures" \
  test_dashboard_rolls_back_when_old_window_close_fails
test_case "agent dashboard: tracks obsolete session teardown failures" \
  test_dashboard_tracks_obsolete_session_teardown_failures
test_case "agent dashboard: preserves state on teardown failures" \
  test_dashboard_preserves_state_when_view_teardown_fails
test_case "agent dashboard: rechecks membership after initial state write" \
  test_dashboard_rechecks_membership_after_initial_state_write
test_case "agent dashboard: preserves state when rebuild fails" \
  test_dashboard_preserves_state_when_rebuild_fails
test_case "agent dashboard: preserves old state when cleanup is deferred" \
  test_dashboard_preserves_old_state_when_cleanup_is_deferred
test_case "agent dashboard: tracks rollback close failures" \
  test_dashboard_tracks_replacement_when_rollback_close_fails
test_case "agent dashboard: preserves state when close-terminal fails" \
  test_dashboard_preserves_state_when_close_terminal_fails
test_case "agent dashboard: tracks unlinked session teardown failures" \
  test_dashboard_tracks_unlinked_session_teardown_failures
test_case "agent dashboard: agent unlink syncs dashboard" \
  test_agent_unlink_syncs_dashboard
