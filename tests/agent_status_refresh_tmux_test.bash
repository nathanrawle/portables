#!/usr/bin/env bash

REFRESH_REAL_TMUX=
REFRESH_REAL_SOCKET=
REFRESH_QUEUED_HOOK=

cleanup_refresh_tmux() {
  [[ -z "$REFRESH_QUEUED_HOOK" ]] || kill "$REFRESH_QUEUED_HOOK" >/dev/null 2>&1 || true
  if [[ -n "$REFRESH_REAL_TMUX" && -n "$REFRESH_REAL_SOCKET" ]]; then
    "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" kill-server >/dev/null 2>&1 || true
  fi
}

refresh_tmux() {
  "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" "$@"
}

run_real_refresh_status() {
  TMUX="$REFRESH_REAL_ADDRESS" TMUX_PANE="$REFRESH_REAL_PANE" \
    HOME="$REFRESH_REAL_HOME" CLAUDE_CONFIG_DIR="$REFRESH_REAL_CONFIG" \
    PATH="$REFRESH_REAL_BIN:$PATH" "$REPO_ROOT/home/.local/bin/taw-agent-status" "$@"
}

reset_real_refresh_timer() {
  refresh_tmux set-option -gu @taw_agent_refresh_at
}

hold_status_lock() {
  local server
  server="$(refresh_tmux display-message -p '#{pid}')"
  exec 8>>"/tmp/taw-agent-locks-$UID/$server.taw-agent-status"
  perl -MFcntl=:flock -e 'open(my $fh, ">&=8") or die $!; flock($fh, LOCK_EX) or die $!'
}

test_real_refresh_lifecycle_and_guard() {
  local pane root owner window started state meta snapshot revision address i native_at event_at

  REFRESH_REAL_TMUX="$(command -v tmux)" || skip_test 'tmux unavailable'
  REFRESH_REAL_SOCKET="portables-status-refresh-$$-$RANDOM"
  REFRESH_REAL_HOME="$TEST_TMPDIR/home"
  REFRESH_REAL_CONFIG="$TEST_TMPDIR/claude config"
  REFRESH_REAL_BIN="$TEST_TMPDIR/bin"
  mkdir -p "$REFRESH_REAL_HOME/.local/bin" "$REFRESH_REAL_CONFIG/sessions" "$REFRESH_REAL_BIN"
  trap cleanup_refresh_tmux EXIT
  cat >"$REFRESH_REAL_BIN/tmux" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == display-message && "${3:-}" == '#{pid}' \
  && -n "${REFRESH_QUEUE_MARKER:-}" ]]; then
  : >"$REFRESH_QUEUE_MARKER"
fi
if [[ -n "${REFRESH_NEW_REVISION:-}" && "$1" == if-shell && "${6:-}" == *'@taw_agent_state idle' ]]; then
  "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" \
    set-option -p -t "$4" @taw_agent_revision "$REFRESH_NEW_REVISION" || exit 1
fi
if [[ "${REFRESH_ACK_RACE:-}" == 1 && "$1" == show-option \
  && "${5:-}" == @taw_agent_state ]]; then
  "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" "$@"
  "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" \
    set-option -p -t "$4" @taw_agent_state thinking
  exit 0
fi
exec "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" "$@"
MOCK
  chmod +x "$REFRESH_REAL_BIN/tmux"
  export REFRESH_REAL_TMUX REFRESH_REAL_SOCKET
  pane="$(HOME="$REFRESH_REAL_HOME" "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" \
    -f /dev/null new-session -d -P -F '#{pane_id}' -s source \
    "bash -c 'sleep 300 & echo \$! > \"$TEST_TMPDIR/owner\"; wait; while :; do sleep 300; done'")"
  REFRESH_REAL_PANE="$pane"
  REFRESH_REAL_ADDRESS="$(refresh_tmux display-message -p '#{socket_path},#{pid},0')"
  for ((i = 0; i < 100; i++)); do
    [[ ! -s "$TEST_TMPDIR/owner" ]] || break
    sleep 0.02
  done
  [[ -s "$TEST_TMPDIR/owner" ]] || fail 'expected child process identity'
  owner="$(cat "$TEST_TMPDIR/owner")"
  root="$(refresh_tmux display-message -p -t "$pane" '#{pane_pid}')"
  window="$(refresh_tmux display-message -p -t "$pane" '#{window_id}')"
  started="$(TZ=UTC LC_ALL=C ps -p "$owner" -o lstart=)"
  started="${started#"${started%%[![:space:]]*}"}"
  started="${started%"${started##*[![:space:]]}"}"
  jq -n --argjson pid "$owner" --arg start "$started" --arg pane "$pane" \
    --arg window "$window" --arg domain "$(uname -s | tr '[:upper:]' '[:lower:]')" '{
      pid: $pid, kind: "interactive", pidDomain: $domain,
      sessionId: "b666ce8b-aadb-45ec-8e51-95e5bc28e985", procStart: $start,
      tmux: ("source:" + $window + "." + $pane), status: "busy", statusUpdatedAt: 1
    }' >"$REFRESH_REAL_CONFIG/sessions/$owner.json"
  jq '.status = "idle" | .statusUpdatedAt = 2' \
    "$REFRESH_REAL_CONFIG/sessions/$owner.json" >"$TEST_TMPDIR/record"
  mv "$TEST_TMPDIR/record" "$REFRESH_REAL_CONFIG/sessions/$owner.json"
  refresh_tmux set-option -p -t "$pane" @taw_agent claude
  refresh_tmux set-option -p -t "$pane" @taw_agent_state thinking
  refresh_tmux set-option -p -t "$pane" @taw_agent_pane_pid "$root"
  run_real_refresh_status refresh
  assert_eq idle "$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_state)" \
    'expected an already-stale pane without recovery metadata to recover'
  reset_real_refresh_timer
  run_real_refresh_status start claude <<< '{"session_id":"b666ce8b-aadb-45ec-8e51-95e5bc28e985"}'
  run_real_refresh_status hook claude thinking <<< '{"session_id":"b666ce8b-aadb-45ec-8e51-95e5bc28e985"}'
  snapshot="$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_revision)"
  run_real_refresh_status hook claude thinking <<< '{}'
  revision="$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_revision)"
  [[ -n "$revision" && "$revision" != "$snapshot" ]] || fail 'expected hook to change revision'
  meta="$(refresh_tmux show-option -pqv -t "$pane" @taw_claude_status)"
  assert_eq "$owner" "$(jq -r '.route | split("\t")[0]' <<<"$meta")" \
    'expected descendant process tracked at startup'
  jq --argjson at "$(jq '.event_at + 1' <<<"$meta")" \
    '.status = "idle" | .statusUpdatedAt = $at' \
    "$REFRESH_REAL_CONFIG/sessions/$owner.json" >"$TEST_TMPDIR/record"
  mv "$TEST_TMPDIR/record" "$REFRESH_REAL_CONFIG/sessions/$owner.json"
  reset_real_refresh_timer
  REFRESH_NEW_REVISION=1.2.3 run_real_refresh_status refresh
  assert_eq 1.2.3 "$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_revision)" \
    'expected wrapper to change revision before the idle update'
  assert_eq thinking "$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_state)" \
    'expected stale recovery snapshot to preserve new hook'

  reset_real_refresh_timer
  run_real_refresh_status refresh
  state="$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_state)"
  assert_eq idle "$state" 'expected native idle to recover thinking'

  refresh_tmux set-option -p -t "$pane" @taw_agent_state waiting
  REFRESH_ACK_RACE=1 run_real_refresh_status acknowledge "$pane"
  assert_eq thinking "$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_state)" \
    'expected delayed acknowledgement to preserve newer thinking state'

  hold_status_lock
  REFRESH_QUEUE_MARKER="$TEST_TMPDIR/queued-hook" \
    run_real_refresh_status hook claude thinking 8>&- <<< '{}' >"$TEST_TMPDIR/queued-output" 2>&1 &
  REFRESH_QUEUED_HOOK=$!
  for ((i = 0; i < 100; i++)); do
    [[ ! -e "$TEST_TMPDIR/queued-hook" ]] || break
    sleep 0.02
  done
  [[ -e "$TEST_TMPDIR/queued-hook" ]] || fail 'expected thinking hook to wait for status lock'
  jq '.status = "idle" | .statusUpdatedAt = (now * 1000 | floor)' \
    "$REFRESH_REAL_CONFIG/sessions/$owner.json" >"$TEST_TMPDIR/record"
  mv "$TEST_TMPDIR/record" "$REFRESH_REAL_CONFIG/sessions/$owner.json"
  native_at="$(jq '.statusUpdatedAt' "$REFRESH_REAL_CONFIG/sessions/$owner.json")"
  exec 8>&-
  wait "$REFRESH_QUEUED_HOOK" || fail "$(cat "$TEST_TMPDIR/queued-output")"
  REFRESH_QUEUED_HOOK=
  event_at="$(refresh_tmux show-option -pqv -t "$pane" @taw_claude_status | jq '.event_at')"
  (( event_at < native_at )) || fail 'expected hook receipt time to precede interruption during wait'
  reset_real_refresh_timer
  run_real_refresh_status refresh
  assert_eq idle "$(refresh_tmux show-option -pqv -t "$pane" @taw_agent_state)" \
    'expected idle transition during a queued thinking hook to recover'

  kill "$owner"
  reset_real_refresh_timer
  run_real_refresh_status refresh
  assert_eq '' "$(refresh_tmux show-option -pqv -t "$pane" @taw_agent)" \
    'expected abrupt child exit to clear metadata'
  refresh_tmux has-session -t source || fail 'expected source pane session preserved'
  if refresh_tmux has-session -t agents 2>/dev/null; then
    fail 'expected exited agent to be removed from managed session'
  fi

  cat >"$REFRESH_REAL_HOME/.local/bin/taw-agent-status" <<'MOCK'
#!/usr/bin/env bash
"$REFRESH_JOB_STATUS" "$@" || exit $?
[[ "$1" == refresh ]] || exit 0
"$REFRESH_REAL_TMUX" display-message -p '#{socket_path},#{pid}' >"$REFRESH_JOB_ADDRESS.$$" &&
  mv "$REFRESH_JOB_ADDRESS.$$" "$REFRESH_JOB_ADDRESS"
MOCK
  chmod +x "$REFRESH_REAL_HOME/.local/bin/taw-agent-status"
  refresh_tmux set-environment -g REFRESH_JOB_ADDRESS "$TEST_TMPDIR/job-address"
  refresh_tmux set-environment -g REFRESH_JOB_STATUS "$REPO_ROOT/home/.local/bin/taw-agent-status"
  refresh_tmux set-environment -g CLAUDE_CONFIG_DIR "$REFRESH_REAL_CONFIG"
  refresh_tmux source-file "$REPO_ROOT/home/.config/tmux/tmux.conf"
  assert_eq 5 "$(refresh_tmux show-option -gv status-interval)" 'expected five-second refresh'
  address="$(refresh_tmux show-option -gv status-right)"
  [[ "$address" == *'taw-agent-status" refresh'* ]] || fail 'expected quiet status refresh job'
  # Keep the rendering client alive until its asynchronous refresh job reports the server.
  refresh_tmux display-message -p -t "$pane" '#{E:status-right}' \; run-shell '
    i=0
    while [ ! -s "$REFRESH_JOB_ADDRESS" ] && [ "$i" -lt 100 ]; do
      sleep 0.02
      i=$((i + 1))
    done
  ' >/dev/null
  [[ -s "$TEST_TMPDIR/job-address" ]] || fail 'expected status rendering to schedule refresh'
  assert_eq "${REFRESH_REAL_ADDRESS%,*}" "$(<"$TEST_TMPDIR/job-address")" 'expected isolated server routing'
}

test_case 'agent refresh tmux: recovers turns and exits, and guards newer publications' \
  test_real_refresh_lifecycle_and_guard

test_status_lock_recovery() {
  local i script="$REPO_ROOT/home/.local/bin/taw-agent-status"
  REFRESH_REAL_TMUX="$(command -v tmux)" || skip_test 'tmux unavailable'
  REFRESH_REAL_SOCKET="status-recovery-$$-$RANDOM"
  export REFRESH_REAL_TMUX REFRESH_REAL_SOCKET
  trap cleanup_refresh_tmux EXIT
  export TMUX_PANE TMUX
  TMUX_PANE="$(refresh_tmux -f /dev/null new-session -dP -F '#{pane_id}' 'sleep 60')"
  TMUX="$(refresh_tmux display-message -p '#{socket_path},#{pid},0')"
  mkdir -p "$TEST_TMPDIR/bin"
  cat >"$TEST_TMPDIR/bin/tmux" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == set-option && -n "${CRASH:-}" ]]; then
  kill -KILL "$PPID"
  exit 1
fi
exec "$REFRESH_REAL_TMUX" -L "$REFRESH_REAL_SOCKET" "$@"
MOCK
  chmod +x "$TEST_TMPDIR/bin/tmux"
  export PATH="$TEST_TMPDIR/bin:$PATH"
  CRASH=yes "$script" set codex thinking 2>/dev/null || true
  "$script" set codex waiting &
  REFRESH_QUEUED_HOOK=$!
  for ((i=0; i<60; i++)); do
    kill -0 "$REFRESH_QUEUED_HOOK" 2>/dev/null || break
    sleep 0.03
  done
  if kill -0 "$REFRESH_QUEUED_HOOK" 2>/dev/null; then
    fail 'status lock survived its owner'
  fi
  wait "$REFRESH_QUEUED_HOOK"
  REFRESH_QUEUED_HOOK=
  assert_eq waiting "$(refresh_tmux show-option -pqv -t "$TMUX_PANE" @taw_agent_state)"
}

test_case 'status lock recovers after forced termination' test_status_lock_recovery

test_status_contention() {
  local script="$REPO_ROOT/home/.local/bin/taw-agent-status" output start server
  REFRESH_REAL_TMUX="$(command -v tmux)" || skip_test 'tmux unavailable'
  REFRESH_REAL_SOCKET="status-contention-$$-$RANDOM"
  STATUS_OTHER_SOCKET="$REFRESH_REAL_SOCKET-other"
  trap 'cleanup_refresh_tmux; "$REFRESH_REAL_TMUX" -L "$STATUS_OTHER_SOCKET" kill-server 2>/dev/null || true' EXIT
  export TMUX_PANE TMUX
  TMUX_PANE="$(refresh_tmux -f /dev/null new-session -dP -F '#{pane_id}' 'sleep 60')"
  TMUX="$(refresh_tmux display-message -p '#{socket_path},#{pid},0')"
  "$script" set codex waiting
  hold_status_lock
  output="$("$script" acknowledge 8>&- 2>&1)"
  assert_eq "" "$output"
  assert_eq waiting "$(refresh_tmux show-option -pqv -t "$TMUX_PANE" @taw_agent_state)"

  "$script" set codex idle 8>&- &
  REFRESH_QUEUED_HOOK=$!
  sleep 0.15
  kill -TERM "$REFRESH_QUEUED_HOOK"
  wait "$REFRESH_QUEUED_HOOK" 2>/dev/null || true
  REFRESH_QUEUED_HOOK=

  "$REFRESH_REAL_TMUX" -L "$STATUS_OTHER_SOCKET" -f /dev/null new-session -d 'sleep 60' 8>&-
  server="$("$REFRESH_REAL_TMUX" -L "$STATUS_OTHER_SOCKET" display-message -p '#{socket_path},#{pid},0')"
  TMUX="$server" "$script" set codex thinking %0 8>&-

  start=$SECONDS
  if output="$("$script" start codex 8>&- 2>&1)"; then
    fail 'contended lifecycle update succeeded'
  fi
  (( SECONDS - start <= 2 )) || fail 'lifecycle wait exceeded budget'
  [[ "$output" == *'failed to update'* ]] || fail "$output"
  exec 8>&-
  "$script" acknowledge
  assert_eq acknowledged "$(refresh_tmux show-option -pqv -t "$TMUX_PANE" @taw_agent_state)"

  if [[ "$OSTYPE" == darwin* ]]; then
    if TAW_AGENT_STATUS_LOCKF=/usr/bin/false "$script" set codex idle 2>/dev/null; then
      fail 'failed lock allowed publication'
    fi
    assert_eq acknowledged "$(refresh_tmux show-option -pqv -t "$TMUX_PANE" @taw_agent_state)"
    printf '#!/bin/sh\nexit 64\n' >"$TEST_TMPDIR/legacy"
    chmod +x "$TEST_TMPDIR/legacy"
    TAW_AGENT_STATUS_LOCKF="$TEST_TMPDIR/legacy" "$script" set codex idle
    assert_eq idle "$(refresh_tmux show-option -pqv -t "$TMUX_PANE" @taw_agent_state)"
  fi
}

test_case 'status contention isolates servers and cancels waiters' test_status_contention

test_dashboard_lock_release() {
  local i
  REFRESH_REAL_TMUX="$(command -v tmux)" || skip_test 'tmux unavailable'
  REFRESH_REAL_SOCKET="status-dashboard-$$-$RANDOM"
  trap cleanup_refresh_tmux EXIT
  export HOME="$TEST_TMPDIR/home" TAW_AGENT_DASHBOARD_STATE_FILE="$TEST_TMPDIR/state"
  mkdir -p "$HOME/.local/bin"
  touch "$TAW_AGENT_DASHBOARD_STATE_FILE"
  refresh_tmux -f /dev/null new-session -d 'sleep 60'
  export TMUX
  TMUX="$(refresh_tmux display-message -p '#{socket_path},#{pid},0')"
  cat >"$HOME/.local/bin/taw-agent-dashboard" <<'MOCK'
#!/usr/bin/env bash
server="$(tmux display-message -p '#{pid}')"
exec 8>>"/tmp/taw-agent-locks-$UID/$server.taw-agent-link-session"
perl -MFcntl=:flock -e 'open(my $fh, ">&=8") or die $!; flock($fh, LOCK_EX | LOCK_NB) or die $!' &&
  touch "$HOME/released"
MOCK
  chmod +x "$HOME/.local/bin/taw-agent-dashboard"
  "$REPO_ROOT/home/.local/bin/taw-agent-status" sync
  for ((i=0; i<100; i++)); do
    [[ ! -f "$HOME/released" ]] || return 0
    sleep 0.02
  done
  fail 'dashboard could not acquire the session lock'
}

test_case 'dashboard sync can reacquire the session lock' test_dashboard_lock_release

test_codex_attention() {
  local script="$REPO_ROOT/home/.local/bin/taw-agent-status"
  local permission='{"hook_event_name":"PermissionRequest"}' counts config
  local question='{"hook_event_name":"PreToolUse","tool_name":"request_user_input_async"}'
  export CODEX_HOME="$TEST_TMPDIR/codex home"
  mkdir -p "$CODEX_HOME"
  REFRESH_REAL_TMUX="$(command -v tmux)" || skip_test 'tmux unavailable'
  REFRESH_REAL_SOCKET="codex-attention-$$-$RANDOM"
  trap cleanup_refresh_tmux EXIT
  export TMUX_PANE TMUX
  TMUX_PANE="$(refresh_tmux -f /dev/null new-session -dP -F '#{pane_id}' 'sleep 60')"
  TMUX="$(refresh_tmux display-message -p '#{socket_path},#{pid},0')"
  "$script" set codex waiting <<<"$permission"
  assert_eq waiting "$(refresh_tmux show-option -pqv @taw_agent_state)"
  for config in 'invalid =' 'approvals_reviewer = "user"' '[profile]'; do
    echo "$config" >"$CODEX_HOME/config.toml"
    "$script" set codex thinking </dev/null
    "$script" set codex waiting <<<"$permission"
    assert_eq waiting "$(refresh_tmux show-option -pqv @taw_agent_state)"
  done
  echo 'approvals_reviewer = "auto_review"' >"$CODEX_HOME/config.toml"
  "$script" set codex thinking </dev/null
  "$script" set codex waiting <<<"$permission"
  assert_eq thinking "$(refresh_tmux show-option -pqv @taw_agent_state)"
  "$script" set codex waiting <<< '{"hook_event_name":"PermissionRequest","approvals_reviewer":"user"}'
  assert_eq waiting "$(refresh_tmux show-option -pqv @taw_agent_state)"
  "$script" set codex thinking <<< '{"hook_event_name":"UserPromptSubmit"}'
  "$script" set codex waiting <<<"$question"
  assert_eq thinking "$(refresh_tmux show-option -pqv @taw_agent_state)"
  "$script" set codex thinking <<< '{"hook_event_name":"PostToolUse","tool_name":"request_user_input_async"}'
  "$script" refresh
  "$script" set codex thinking </dev/null
  counts="$("$script" counts)"
  [[ "$counts" == *'󰹇 1'* ]] || fail "$counts"
  [[ "$counts" == *'󰔟 1'* ]] || fail "$counts"
  "$script" set codex idle </dev/null
  counts="$("$script" counts)"
  [[ "$counts" == *'󰹇 1'* ]] || fail "$counts"
  [[ "$counts" == *'󰚩 1'* ]] || fail "$counts"

  "$script" acknowledge
  assert_eq acknowledged "$(refresh_tmux show-option -pqv @taw_question)"
  "$script" set codex waiting <<<"$question"
  assert_eq waiting "$(refresh_tmux show-option -pqv @taw_question)"
  "$script" dismiss
  assert_eq '' "$(refresh_tmux show-option -pqv @taw_question)"
  assert_eq idle "$(refresh_tmux show-option -pqv @taw_agent_state)"
  "$script" set codex waiting <<<"$question"
  "$script" set codex thinking <<< '{"hook_event_name":"UserPromptSubmit"}'
  assert_eq '' "$(refresh_tmux show-option -pqv @taw_question)"
  "$script" set codex waiting <<<"$question"
  "$script" set codex idle <<< '{"hook_event_name":"Interrupt"}'
  assert_eq '' "$(refresh_tmux show-option -pqv @taw_question)"
  "$script" set codex waiting <<<"$question"
  "$script" clear
  assert_eq '' "$(refresh_tmux show-option -pqv @taw_question)"
}

test_case 'Codex attention follows reviewer and user submissions' test_codex_attention
