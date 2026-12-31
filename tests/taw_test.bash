#!/usr/bin/env bash

. "$TESTS_DIR/lib/taw_test_helpers.bash"


make_real_tmux_wrapper() {
  local root="$1"
  local bin="$root/bin"

  mkdir -p "$bin"
  cat >"$bin/tmux" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

: "${TAW_REAL_TMUX_BIN:?}"
: "${TAW_REAL_TMUX_SOCKET:?}"
: "${TAW_TMUX_LOG:?}"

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
} >>"$TAW_TMUX_LOG"

case "${1:-}" in
  attach-session|switch-client) exit 0 ;;
esac

exec "$TAW_REAL_TMUX_BIN" -L "$TAW_REAL_TMUX_SOCKET" -f /dev/null "$@"
EOF
  chmod +x "$bin/tmux"
  printf '%s\n' "$bin"
}

cleanup_real_tmux() {
  "$REAL_TMUX_BIN_FOR_CLEANUP" -L "$REAL_TMUX_SOCKET_FOR_CLEANUP" \
    kill-server >/dev/null 2>&1 || true
}

real_tmux_session_id() {
  local tmux_bin="$1"
  local socket="$2"
  local expected_name="$3"
  local session_id session_name

  while IFS=$'\t' read -r session_id session_name; do
    if [[ "$session_name" = "$expected_name" ]]; then
      printf '%s\n' "$session_id"
      return 0
    fi
  done < <("$tmux_bin" -L "$socket" list-sessions -F $'#{session_id}\t#{session_name}')

  return 1
}

make_fake_fzf() {
  local bin="$1"

  cat >"$bin/fzf" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "${1:-}" = --version ]]; then
  if [[ -n "${TAW_FZF_VERSION_LOG:-}" ]]; then
    printf '%s\n' version >>"$TAW_FZF_VERSION_LOG"
  fi
  printf '%s\n' "${TAW_FAKE_FZF_VERSION:-0.74.2}"
  exit "${TAW_FAKE_FZF_VERSION_STATUS:-0}"
fi

print_query=0
expects_key=0
prints_key=0
supports_create=0
uses_ansi=0
initial_query=""
args=( "$@" )
for ((i = 0; i < ${#args[@]}; i++)); do
  case "${args[$i]}" in
    --print-query)
      print_query=1
      ;;
    --ansi)
      uses_ansi=1
      ;;
    --expect=*)
      expects_key=1
      ;;
    --bind=*)
      if [[ "${args[$i]}" == *"print("*"+accept"* ]]; then
        prints_key=1
      fi
      if [[ "${args[$i]}" == *"print(create)+accept"* ]]; then
        supports_create=1
      fi
      ;;
    --query=*)
      initial_query="${args[$i]#*=}"
      ;;
    --query)
      if (( i + 1 < ${#args[@]} )); then
        initial_query="${args[$((i + 1))]}"
      fi
      ;;
  esac
done

emit_line() {
  local value="$1"

  if (( uses_ansi )); then
    while [[ "$value" =~ $'\e'\[[0-9\;]*m ]]; do
      value="${value/"${BASH_REMATCH[0]}"/}"
    done
  fi
  printf '%s\n' "$value"
}

normalize_line() {
  local value="$1"

  while [[ "$value" =~ $'\e'\[[0-9\;]*m ]]; do
    value="${value/"${BASH_REMATCH[0]}"/}"
  done
  printf '%s\n' "$value"
}

if [[ -n "${TAW_FZF_ARGS_LOG:-}" ]]; then
  printf '%s\t' "${args[@]}" >>"$TAW_FZF_ARGS_LOG"
  printf '\n' >>"$TAW_FZF_ARGS_LOG"
fi

if [[ -n "${TAW_FAKE_FZF_STARTED_FILE:-}" ]]; then
  : >"$TAW_FAKE_FZF_STARTED_FILE"
fi
if [[ -n "${TAW_FAKE_FZF_EXIT_FILE:-}" ]]; then
  trap 'echo "$?" >"$TAW_FAKE_FZF_EXIT_FILE"' EXIT
fi
if [[ -n "${TAW_FAKE_FZF_WAIT_FOR_FILE:-}" ]]; then
  for ((attempt = 0; attempt < 200; attempt++)); do
    [[ -f "$TAW_FAKE_FZF_WAIT_FOR_FILE" ]] && break
    sleep 0.01
  done
  [[ -f "$TAW_FAKE_FZF_WAIT_FOR_FILE" ]] || exit 98
fi
if [[ "${TAW_FAKE_FZF_CANCEL_BEFORE_READ:-0}" = 1 ]]; then
  exit 130
fi

lines=()
if [[ "${TAW_FAKE_FZF_CLOSE_EARLY:-0}" = 1 ]]; then
  IFS= read -r line && lines+=( "$line" )
  exec 0<&-
else
  while IFS= read -r line; do
    lines+=( "$line" )
  done
fi

count_file="${TAW_FAKE_FZF_COUNT_FILE:-${TAW_TMUX_LOG:-/tmp/fzf}.fzf.count}"
count=1
if [[ -f "$count_file" ]]; then
  count="$(<"$count_file")"
fi
count=$((count + 1))
printf '%s\n' "$count" >"$count_file"
call_number=$((count - 1))
if [[ "$call_number" = 1 && -n "${TAW_FAKE_FZF_AFTER_READ_SCRIPT:-}" ]]; then
  bash "$TAW_FAKE_FZF_AFTER_READ_SCRIPT"
fi

key=""
if [[ -n "${TAW_FAKE_FZF_KEYS:-}" ]]; then
  configured_keys=()
  while IFS= read -r configured_key; do
    configured_keys+=( "$configured_key" )
  done <<<"$TAW_FAKE_FZF_KEYS"
  if (( call_number <= ${#configured_keys[@]} )); then
    key="${configured_keys[$((call_number - 1))]}"
  fi
fi
[[ "$key" = none ]] && key=""

output_query="$initial_query"
if [[ -n "${TAW_FAKE_FZF_OUTPUT_QUERIES:-}" ]]; then
  configured_queries=()
  while IFS= read -r configured_query; do
    configured_queries+=( "$configured_query" )
  done <<<"$TAW_FAKE_FZF_OUTPUT_QUERIES"
  if (( call_number <= ${#configured_queries[@]} )); then
    output_query="${configured_queries[$((call_number - 1))]}"
  fi
fi

if [[ "${TAW_FAKE_FZF_FAIL_ON_SECOND:-0}" = 1 && "$count" -gt 2 ]]; then
  exit 91
fi

if [[ -n "${TAW_FZF_INPUT_LOG:-}" ]]; then
  printf '%s\n' "${lines[@]}" >>"$TAW_FZF_INPUT_LOG"
fi

if [[ -n "${TAW_FAKE_FZF_STATUS:-}" ]]; then
  exit "$TAW_FAKE_FZF_STATUS"
fi

if [[ "${TAW_FAKE_FZF_CANCEL:-0}" = 1 ]]; then
  exit 130
fi
if [[ "$key" = cancel ]]; then
  exit 130
fi

if [[ ${#lines[@]} -eq 0 ]]; then
  exit 1
fi

if [[ -n "${TAW_FAKE_FZF_NO_MATCH_QUERY:-}" ]]; then
  output_query="${TAW_FAKE_FZF_NO_MATCH_QUERY}"
  if (( expects_key )) && [[ "$key" = ctrl-d ]]; then
    printf '%s\n%s\n' "$output_query" "$key"
    exit 1
  fi
  if (( supports_create )); then
    if (( print_query )); then
      printf '%s\n' "$output_query"
    fi
    printf 'create\n%s\n' "$output_query"
    exit 0
  fi
  exit 1
fi

if (( print_query )); then
  printf '%s\n' "$output_query"
fi
if (( expects_key || prints_key )); then
  printf '%s\n' "$key"
fi
if [[ "$key" = tab ]]; then
  exit 0
fi

if [[ "$call_number" = 1 && -n "${TAW_FAKE_FZF_SELECTION:-}" ]]; then
  emit_line "$TAW_FAKE_FZF_SELECTION"
  exit 0
fi

if [[ -n "${TAW_FAKE_FZF_MATCH:-}" ]]; then
  for line in "${lines[@]}"; do
    match_line="$(normalize_line "$line")"
    if [[ "$match_line" == *"$TAW_FAKE_FZF_MATCH"* ]]; then
      emit_line "$line"
      exit 0
    fi
  done
  if [[ "${TAW_FAKE_FZF_MATCH_FALLBACK_OK:-0}" = 1 ]]; then
    exit 2
  fi
  exit 1
fi

index="${TAW_FAKE_FZF_INDEX:-1}"
if [[ "$index" =~ ^[0-9]+$ ]] && (( index >= 1 && index <= ${#lines[@]} )); then
  emit_line "${lines[$((index - 1))]}"
  exit 0
fi

exit 1
EOF
  chmod +x "$bin/fzf"
}

make_path_without_fzf() {
  local bin="$1"

  ln -sf "$(command -v bash)" "$bin/bash"
  ln -sf "$(command -v cat)" "$bin/cat"
  ln -sf "$(command -v git)" "$bin/git"
  ln -sf "$(command -v find)" "$bin/find"
  ln -sf "$(command -v mkdir)" "$bin/mkdir"
  ln -sf "$(command -v mktemp)" "$bin/mktemp"
  ln -sf "$(command -v mv)" "$bin/mv"
  ln -sf "$(command -v rm)" "$bin/rm"
  ln -sf "$(command -v rmdir)" "$bin/rmdir"
  ln -sf "$(command -v sleep)" "$bin/sleep"
  ln -sf "$(command -v zsh)" "$bin/zsh"
  printf '%s\n' "$bin"
}

make_fake_fc_list() {
  local bin="$1"

  cat >"$bin/fc-list" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "${TAW_FAKE_FONT_HAS_NERD:-0}" = 1 ]]; then
  printf 'Maple Mono NF\n'
fi
EOF
  chmod +x "$bin/fc-list"
}

make_fake_git_url_clone() {
  local bin="$1"
  local real_git

  real_git="$(command -v git)"
  rm -f "$bin/git"
  cat >"$bin/git" <<EOF
#!/usr/bin/env bash
set -euo pipefail

real_git="$real_git"

if [[ "\${1:-}" = clone && -n "\${TAW_FAKE_GIT_CLONE_SOURCE:-}" ]]; then
  if [[ "\${2:-}" = --bare && "\${3:-}" = "\${TAW_FAKE_GIT_CLONE_URL:-}" ]]; then
    if [[ "\${TAW_FAKE_GIT_CLONE_FAIL:-0}" = 1 ]]; then
      exit 1
    fi
    exec "\$real_git" clone --bare "\$TAW_FAKE_GIT_CLONE_SOURCE" "\${4:-}"
  elif [[ "\${2:-}" = "\${TAW_FAKE_GIT_CLONE_URL:-}" ]]; then
    if [[ "\${TAW_FAKE_GIT_CLONE_FAIL:-0}" = 1 ]]; then
      exit 1
    fi
    exec "\$real_git" clone "\$TAW_FAKE_GIT_CLONE_SOURCE" "\${3:-}"
  fi
fi

exec "\$real_git" "\$@"
EOF
  chmod +x "$bin/git"
}

make_logging_git() {
  local bin="$1"
  local real_git

  real_git="$(command -v git)"
  export TAW_REAL_GIT="$real_git"
  rm -f "$bin/git"
  cat >"$bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

: "${TAW_GIT_LOG:?}"
: "${TAW_REAL_GIT:?}"

if [[ -n "${TAW_GIT_MARKER:-}" && " $* " = *" for-each-ref --sort=refname "* ]]; then
  : >"$TAW_GIT_MARKER"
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
} >>"$TAW_GIT_LOG"

exec "$TAW_REAL_GIT" "$@"
EOF
  chmod +x "$bin/git"
}


run_taw() {
  local cwd="$1"
  local taw_path
  shift
  taw_path="${TAW_RUN_PATH:-${TAW_FAKE_TMUX_BIN:+$TAW_FAKE_TMUX_BIN:}$PATH}"

  (
    cd "$cwd" || exit 1
    TAW_FUNC_DIR="$REPO_ROOT/home/.local/share/zsh/functions" \
      PATH="$taw_path" \
      TMUX="${TAW_TEST_TMUX:-}" \
      zsh -fc 'fpath=("$TAW_FUNC_DIR" $fpath); autoload -U taw; taw "$@"' taw "$@"
  )
}

test_layout_with_overrides_and_shell_panes() {
  local repo repo_real fake_bin log no_fzf_path

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  TAW_AGENT='env-agent' TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo" -agent "claude --resume" -ed "nvim ." -sh -sh "npm test"

  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$repo_real"$'\tnvim .'
  assert_file_contains "$log" $'set-window-option\t-t\t@1\tautomatic-rename\toff'
  assert_file_contains "$log" $'set-window-option\t-t\t@1\tallow-rename\toff'
  assert_file_contains "$log" $'rename-window\t-t\t@1\t🏡 repo'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$repo_real"$'\tclaude --resume'
  assert_file_contains "$log" $'split-window\t-v\t-P\t-F\t#{pane_id}\t-t\t%2\t-c\t'"$repo_real"
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%3\t-c\t'"$repo_real"$'\tnpm test'
  assert_file_not_contains "$log" $'send-keys\t'
  assert_file_not_contains "$log" $'env-agent'
  assert_file_contains "$log" $'select-pane\t-t\t%1'
  assert_file_contains "$log" $'select-window\t-t\t@1'
  assert_file_contains "$log" $'attach-session\t-t\t$1'
}

test_new_session_window_uses_home_and_session_name() {
  local repo fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  TAW_ICONS=nerd TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$repo" -p "$repo"
  assert_file_contains "$log" $'-s\trepo\t-n\t🏡 repo\t-c\t'
  assert_file_contains "$log" $'rename-window\t-t\t@1\t🏡 repo'
}

test_real_tmux_prefix_session_does_not_count_as_exact_match() {
  local repo other repo_real real_tmux fake_bin no_fzf_path log socket session_id

  real_tmux="$(command -v tmux)" || skip_test 'tmux unavailable'
  repo="$TEST_TMPDIR/foo"
  other="$TEST_TMPDIR/other"
  make_git_repo "$repo"
  mkdir -p "$other"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_real_tmux_wrapper "$TEST_TMPDIR/real-tmux")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  socket="taw-test-$$-$RANDOM"
  REAL_TMUX_BIN_FOR_CLEANUP="$real_tmux"
  REAL_TMUX_SOCKET_FOR_CLEANUP="$socket"
  trap cleanup_real_tmux EXIT

  "$real_tmux" -L "$socket" -f /dev/null new-session -d -s foobar -c "$other" \
    zsh >/dev/null 2>&1
  EDITOR=zsh TAW_REAL_TMUX_BIN="$real_tmux" TAW_REAL_TMUX_SOCKET="$socket" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  session_id="$(real_tmux_session_id "$real_tmux" "$socket" foo)"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tfoo\t-n\t🏡 foo\t-c\t'"$repo_real"
  assert_file_contains "$log" $'attach-session\t-t\t'"$session_id"
}

test_real_tmux_preserves_dotted_name_and_uses_created_session_id() {
  local repo repo_real real_tmux fake_bin no_fzf_path log socket session_id

  real_tmux="$(command -v tmux)" || skip_test 'tmux unavailable'
  repo="$TEST_TMPDIR/foo.bar"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_real_tmux_wrapper "$TEST_TMPDIR/real-tmux")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  socket="taw-test-$$-$RANDOM"
  REAL_TMUX_BIN_FOR_CLEANUP="$real_tmux"
  REAL_TMUX_SOCKET_FOR_CLEANUP="$socket"
  trap cleanup_real_tmux EXIT

  "$real_tmux" -L "$socket" -f /dev/null new-session -d -s taw-bootstrap \
    zsh >/dev/null 2>&1
  EDITOR=zsh TAW_REAL_TMUX_BIN="$real_tmux" TAW_REAL_TMUX_SOCKET="$socket" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  session_id="$(real_tmux_session_id "$real_tmux" "$socket" foo.bar)"
  assert_eq "🏡 foo.bar" "$("$real_tmux" -L "$socket" display-message -p -t "$session_id:" '#{window_name}')" \
    "expected first window name to match the preserved session name"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tfoo.bar'
  assert_file_contains "$log" $'attach-session\t-t\t'"$session_id"
  assert_file_not_contains "$log" $'attach-session\t-t\tfoo.bar'
}

test_real_tmux_distinguishes_dotted_and_underscore_names() {
  local repo real_tmux fake_bin no_fzf_path log socket session_count session_id original

  real_tmux="$(command -v tmux)" || skip_test 'tmux unavailable'
  repo="$TEST_TMPDIR/foo.bar"
  make_git_repo "$repo"
  fake_bin="$(make_real_tmux_wrapper "$TEST_TMPDIR/real-tmux")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  socket="taw-test-$$-$RANDOM"
  REAL_TMUX_BIN_FOR_CLEANUP="$real_tmux"
  REAL_TMUX_SOCKET_FOR_CLEANUP="$socket"
  trap cleanup_real_tmux EXIT

  "$real_tmux" -L "$socket" -f /dev/null new-session -d -s foo_bar \
    zsh >/dev/null 2>&1
  original="$("$real_tmux" -L "$socket" list-panes -t foo_bar -F '#{pane_id}:#{pane_pid}')"
  EDITOR=zsh TAW_REAL_TMUX_BIN="$real_tmux" \
    TAW_REAL_TMUX_SOCKET="$socket" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  session_id="$(real_tmux_session_id "$real_tmux" "$socket" foo.bar)"
  session_count="$("$real_tmux" -L "$socket" list-sessions -F '#{session_id}' | wc -l | tr -d ' ')"
  assert_eq "2" "$session_count" "dotted and underscore names must remain distinct"
  assert_eq "$original" "$("$real_tmux" -L "$socket" list-panes -t foo_bar -F '#{pane_id}:#{pane_pid}')" \
    'creating a dotted session must preserve the underscore session'
  assert_file_contains "$log" $'attach-session\t-t\t'"$session_id"
}

test_real_tmux_existing_window_preserves_active_pane() {
  local repo other repo_real real_tmux fake_bin no_fzf_path log socket
  local matching_pane active_pane selected_pane

  real_tmux="$(command -v tmux)" || skip_test 'tmux unavailable'
  repo="$TEST_TMPDIR/repo"
  other="$TEST_TMPDIR/other"
  make_git_repo "$repo"
  mkdir -p "$other"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_real_tmux_wrapper "$TEST_TMPDIR/real-tmux")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  socket="taw-test-$$-$RANDOM"
  REAL_TMUX_BIN_FOR_CLEANUP="$real_tmux"
  REAL_TMUX_SOCKET_FOR_CLEANUP="$socket"
  trap cleanup_real_tmux EXIT

  matching_pane="$(
    "$real_tmux" -L "$socket" -f /dev/null new-session -d -P \
      -F '#{pane_id}' -s repo -n repo -c "$repo_real" zsh -f
  )"
  active_pane="$(
    "$real_tmux" -L "$socket" -f /dev/null split-window -d -P \
      -F '#{pane_id}' -t repo: -c "$other" zsh -f
  )"
  "$real_tmux" -L "$socket" select-pane -t "$active_pane"

  EDITOR=zsh TAW_REAL_TMUX_BIN="$real_tmux" TAW_REAL_TMUX_SOCKET="$socket" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  selected_pane="$(
    "$real_tmux" -L "$socket" display-message -p -t repo: '#{pane_id}'
  )"
  assert_eq "$active_pane" "$selected_pane" \
    "expected existing window reuse to preserve its active pane"
  [[ "$matching_pane" != "$active_pane" ]] \
    || fail "expected the matching and active panes to differ"
  assert_file_contains "$log" $'select-window\t-t\t'
  assert_file_not_contains "$log" $'select-pane\t'
}

test_taw_agent_whitespace_only_defaults_to_codex() {
  local repo repo_real fake_bin log no_fzf_path

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  TAW_AGENT='   ' TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$repo_real"$'\t~/.local/bin/codex-tmux'
  assert_file_contains "$log" $'select-pane\t-t\t%1'
}

test_taw_agent_env_override_uses_trimmed_value() {
  local repo repo_real fake_bin log no_fzf_path

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  TAW_AGENT='  sleepy --watch  ' TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$repo_real"$'\tsleepy --watch'
  assert_file_contains "$log" $'select-pane\t-t\t%1'
}

test_existing_session_adds_window_and_selects_it_before_attach() {
  local repo repo_real fake_bin log no_fzf_path sessions

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'repo\t'"$repo_real"$'\n'

  EDITOR=vim TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\trepo\t-c\t'"$repo_real"$'\tvim'
  assert_file_contains "$log" $'set-window-option\t-t\t@1\tautomatic-rename\toff'
  assert_file_contains "$log" $'set-window-option\t-t\t@1\tallow-rename\toff'
  assert_file_contains "$log" $'rename-window\t-t\t@1\trepo'
  assert_file_contains "$log" $'select-window\t-t\t@1'
  assert_file_contains "$log" $'select-pane\t-t\t%1'
  assert_file_contains "$log" $'attach-session\t-t\t$1'
}

test_existing_worktree_window_is_reused() {
  local repo repo_real fake_bin log panes no_fzf_path sessions

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  mkdir -p "$repo/src"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'@9\t%9\t'"$repo_real"$'/src\n'
  sessions=$'repo\t'"$repo_real"$'\n'

  EDITOR=vim TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_PANES="$panes" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_contains "$log" $'list-panes\t-s\t-t\t$1:\t-F\t#{window_id}\t#{pane_id}\t#{pane_current_path}'
  assert_file_contains "$log" $'select-window\t-t\t@9'
  assert_file_contains "$log" $'attach-session\t-t\t$1'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'new-session\t'
  assert_file_not_contains "$log" $'split-window\t'
  assert_file_not_contains "$log" $'rename-window\t'
}

test_taw_agent_env_disables_existing_window_reuse() {
  local repo repo_real fake_bin log panes no_fzf_path sessions

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  mkdir -p "$repo/src"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'@9\t%9\t'"$repo_real"$'/src\n'
  sessions=$'repo\t'"$repo_real"$'\n'

  TAW_AGENT='  env-agent  ' EDITOR=vim TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_PANES="$panes" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_not_contains "$log" $'list-panes\t-s\t-t\t$1:\t-F\t#{window_id}\t#{pane_id}\t#{pane_current_path}'
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\trepo\t-c\t'"$repo_real"$'\tvim'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$repo_real"$'\tenv-agent'
  assert_file_not_contains "$log" $'select-window\t-t\t@9'
}

test_named_branch_checks_out_normal_repo() {
  local repo worktree_real fake_bin log branch

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR="vim -u NONE" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b develop

  worktree_real="$(cd "$repo/.worktrees/develop" && pwd -P)"
  branch="$(git -C "$worktree_real" branch --show-current)"
  assert_eq "develop" "$branch" "expected named branch worktree"
  assert_eq "main" "$(git -C "$repo" branch --show-current)" \
    "expected the primary worktree branch to remain unchanged"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$worktree_real"$'\tvim -u NONE'
  assert_file_contains "$log" $'rename-window\t-t\t@1\t🏡 repo'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$worktree_real"$'\t~/.local/bin/codex-tmux'
  assert_file_not_contains "$log" $'send-keys\t'
}

test_normal_repo_no_explicit_branch_uses_picker_and_tracks_remote_branch() {
  local repo worktree_real fake_bin log branch upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=$'feature/foo\tbranch' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo"

  worktree_real="$(cd "$repo/.worktrees/feature/foo" && pwd -P)"
  branch="$(git -C "$worktree_real" branch --show-current)"
  upstream_ref="$(git -C "$worktree_real" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq "feature/foo" "$branch" "expected picker branch worktree"
  assert_eq "origin/feature/foo" "$upstream_ref" "expected remote branch tracking"
  assert_eq "main" "$(git -C "$repo" branch --show-current)" \
    "expected the primary worktree branch to remain unchanged"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$worktree_real"$'\tvim'
  assert_file_not_contains "$log" $'send-keys\t'
}

test_normal_repo_picker_lists_deduped_branches() {
  local repo fake_bin log fzf_log remote_count

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" remote add upstream "$TEST_TMPDIR/upstream.git"
  git -C "$repo" update-ref refs/remotes/origin/main refs/heads/develop
  git -C "$repo" update-ref refs/remotes/upstream/remote-only refs/heads/main
  git -C "$repo" update-ref refs/remotes/origin/remote-only refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=$'remote-only\tbranch' TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo"

  remote_count="$(grep -F $'remote-only\e[0m\tbranch' "$fzf_log" | wc -l | tr -d ' ')"
  assert_eq "1" "$remote_count" "expected duplicate remote branches to dedupe to one picker row"
  assert_file_contains "$fzf_log" \
    $'  \e[31mremote-only\e[0m\tbranch\tremote-only\trefs/remotes/origin/remote-only\t'
  assert_file_not_contains "$fzf_log" $'\tbranch\tmain\t'
  assert_file_not_contains "$fzf_log" $'origin/main'
  assert_file_not_contains "$fzf_log" $'upstream/remote-only'
}

test_branch_picker_loads_remotes_once() {
  local repo repo_real fake_bin no_fzf_path log git_log remote_call

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" remote add upstream "$TEST_TMPDIR/upstream.git"
  git -C "$repo" remote add team/nested "$TEST_TMPDIR/team.git"
  git -C "$repo" update-ref refs/remotes/origin/remote-a refs/heads/main
  git -C "$repo" update-ref refs/remotes/upstream/remote-b refs/heads/develop
  git -C "$repo" update-ref refs/remotes/team/nested/remote-c refs/heads/main
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  make_logging_git "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  git_log="$TEST_TMPDIR/git.log"
  export TAW_GIT_LOG="$git_log"

  EDITOR=vim TAW_FAKE_FZF_CANCEL=1 \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
  run_taw "$repo" --mode=branch
  unset TAW_GIT_LOG
  unset TAW_REAL_GIT

  remote_call=$'-C\t'"$repo_real"$'\tremote'
  assert_eq "1" "$(grep -Fxc -- "$remote_call" "$git_log")" \
    "expected branch picker to load configured remotes once"
}

test_normal_repo_no_explicit_branch_without_fzf_opens_repo_unchanged() {
  local repo repo_real fake_bin log branch no_fzf_path

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -p "$repo"

  branch="$(git -C "$repo" branch --show-current)"
  assert_eq "main" "$branch" "expected repo to remain on current branch"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$repo_real"$'\tvim'
}

test_normal_linked_worktree_resolves_primary_project() {
  local repo worktree worktree_real fake_bin log no_fzf_path

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/develop"
  make_git_repo "$repo"
  git -C "$repo" worktree add -q "$worktree" develop
  worktree_real="$(cd "$worktree" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$TEST_TMPDIR" -p "$worktree"

  assert_file_contains "$log" \
    $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$worktree_real"$'\tvim'
}

test_normal_repo_picker_cancel_returns_success_without_tmux() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_CANCEL=1 TAW_FAKE_FZF_MATCH=$'main\tbranch' TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo"

  [[ ! -f "$log" ]] || fail "expected tmux not to run after picker cancel"
}

assert_automatic_picker_errors_stop_before_tmux() {
  local fake_bin log status

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  for status in 1 2; do
    if EDITOR=vim TAW_FAKE_FZF_STATUS="$status" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$@" 2>"$TEST_TMPDIR/stderr"; then
      fail "expected fzf status $status to fail branch selection"
    fi
    assert_file_contains "$TEST_TMPDIR/stderr" "branch selection failed"
    [[ ! -f "$log" ]] || fail "expected tmux not to run after fzf status $status"
  done
}

test_normal_repo_picker_error_fails_without_tmux() {
  local repo="$TEST_TMPDIR/repo"

  make_git_repo "$repo"
  assert_automatic_picker_errors_stop_before_tmux "$repo" -p "$repo"
}

test_explicit_normal_origin_topic_local_branch_wins_over_remote() {
  local repo fake_bin log branch

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" branch origin/topic main
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/topic refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b origin/topic

  branch="$(git -C "$repo/.worktrees/origin/topic" branch --show-current)"
  assert_eq "origin/topic" "$branch" "expected exact local branch to win"
  assert_eq "main" "$(git -C "$repo" branch --show-current)" \
    "expected the primary worktree branch to remain unchanged"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo'
}

check_remote_topic_collision() {
  local repo="$TEST_TMPDIR/repo" fake_bin worktree
  worktree="$repo/.worktrees/topic"
  make_git_repo "$repo"
  git -C "$repo" branch origin/topic main
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/topic refs/heads/develop
  if [[ "$1" == existing ]]; then
    git -C "$repo" worktree add -q --detach "$worktree" main
  fi
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"

  printf 'y\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$TEST_TMPDIR/tmux.log" \
    run_taw "$repo" -p "$repo" -b topic

  assert_eq "refs/heads/topic" "$(git -C "$worktree" symbolic-ref HEAD)"
  assert_eq "$(git -C "$repo" rev-parse refs/heads/develop)" "$(git -C "$worktree" rev-parse HEAD)"
  assert_eq "refs/remotes/origin/topic" "$(git -C "$worktree" rev-parse --symbolic-full-name '@{u}')"
}

test_remote_topic_collision_new_worktree() {
  check_remote_topic_collision new
}

test_remote_topic_collision_existing_worktree() {
  check_remote_topic_collision existing
}

test_explicit_normal_longest_remote_prefix_resolves_to_nested_remote_branch() {
  local repo fake_bin log branch upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" config remote.foo.url "$TEST_TMPDIR/foo.git"
  git -C "$repo" config remote.foo.fetch "+refs/heads/*:refs/remotes/foo/*"
  git -C "$repo" config remote.foo/bar.url "$TEST_TMPDIR/foo-bar.git"
  git -C "$repo" config remote.foo/bar.fetch "+refs/heads/*:refs/remotes/foo/bar/*"
  git -C "$repo" update-ref refs/remotes/foo/bar/topic refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b foo/bar/topic

  branch="$(git -C "$repo/.worktrees/topic" branch --show-current)"
  upstream_ref="$(git -C "$repo/.worktrees/topic" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq "topic" "$branch" "expected longest remote prefix to resolve nested remote branch"
  assert_eq "foo/bar/topic" "$upstream_ref" "expected nested remote branch tracking"
}

test_explicit_normal_branch_resolves_remote_only_by_branch_name() {
  local repo fake_bin log branch upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b feature/foo

  branch="$(git -C "$repo/.worktrees/feature/foo" branch --show-current)"
  upstream_ref="$(git -C "$repo/.worktrees/feature/foo" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq "feature/foo" "$branch" "expected remote-only branch to create local branch"
  assert_eq "origin/feature/foo" "$upstream_ref" "expected remote-only branch tracking"
}

test_explicit_normal_branch_ignores_stale_unconfigured_remote_ref() {
  local repo fake_bin log branch upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  git -C "$repo" update-ref refs/remotes/feature/foo refs/heads/main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b feature/foo

  branch="$(git -C "$repo/.worktrees/feature/foo" branch --show-current)"
  upstream_ref="$(git -C "$repo/.worktrees/feature/foo" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq "feature/foo" "$branch" "expected stale unconfigured remote ref to stay on the branch name"
  assert_eq "origin/feature/foo" "$upstream_ref" "expected configured remote to win over stale remote ref"
}

test_explicit_normal_configured_remote_prefix_missing_ref_fails() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" remote add upstream "$TEST_TMPDIR/upstream.git"
  git -C "$repo" update-ref refs/remotes/upstream/origin/topic refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b origin/topic; then
    fail "expected configured remote prefix with missing ref to fail"
  fi
  if git -C "$repo" show-ref --verify --quiet refs/heads/origin/topic; then
    fail "expected origin/topic local branch not to be created from another remote"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after missing configured remote ref"
}

test_explicit_normal_branch_rejects_refs_remotes_prefix() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" branch refs/remotes/origin/topic main
  git -C "$repo" show-ref --verify --quiet refs/heads/refs/remotes/origin/topic
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b refs/remotes/origin/topic; then
    fail "expected refs/remotes input to be rejected"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after rejected branch"
}

test_project_arg_resolves_from_projects_home() {
  local projects_home repo repo_real fake_bin log no_fzf_path

  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/foo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  PROJECTS_HOME="$projects_home" EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p foo

  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tfoo\t-n\t🏡 foo\t-c\t'"$repo_real"$'\tvim'
}

test_project_arg_direct_path_precedes_projects_home() {
  local projects_home direct_repo projects_repo direct_real projects_real fake_bin log no_fzf_path

  projects_home="$TEST_TMPDIR/projects"
  direct_repo="$TEST_TMPDIR/current/foo"
  projects_repo="$projects_home/foo"
  make_git_repo "$direct_repo"
  make_git_repo "$projects_repo"
  direct_real="$(cd "$direct_repo" && pwd -P)"
  projects_real="$(cd "$projects_repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  PROJECTS_HOME="$projects_home" EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/current" -p foo

  assert_file_contains "$log" $'-c\t'"$direct_real"$'\tvim'
  assert_file_not_contains "$log" $'-c\t'"$projects_real"$'\tvim'
}

test_project_arg_plain_path_opens_plain_project() {
  local plain plain_real fake_bin log no_fzf_path

  plain="$TEST_TMPDIR/plain"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  mkdir -p "$plain"
  plain_real="$(cd "$plain" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$plain"

  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tplain\t-n\t🏡 plain\t-c\t'"$plain_real"$'\tvim'
  assert_file_contains "$log" $'select-pane\t-t\t%1'
}

test_plain_project_picker_target_opens_plain_directory() {
  local xdg projects_home plain plain_real fake_bin log fzf_log no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  plain="$projects_home/plain"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$TEST_TMPDIR/elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  mkdir -p "$plain"
  plain_real="$(cd "$plain" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_MATCH="$plain" TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" --pick-project

  assert_file_contains "$fzf_log" "$plain"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tplain\t-n\t🏡 plain\t-c\t'"$plain_real"$'\tvim'
}

test_plain_project_rejects_branch_and_operands() {
  local plain fake_bin log

  plain="$TEST_TMPDIR/plain"
  mkdir -p "$plain" "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$plain" -b develop; then
    fail "expected plain project to reject -b"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after plain -b"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$plain" feature-x; then
    fail "expected plain project to reject positional operands"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after plain positional operands"
}

test_outside_promotion_uses_single_positional_as_project_arg() {
  local repo repo_real fake_bin log no_fzf_path

  repo="$TEST_TMPDIR/repo"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" "$repo"

  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$repo_real"$'\tvim'
}

test_outside_promotion_uses_project_and_operand_positionals() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" branch feature-x main
  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" "$project" feature-x

  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/feature-x" && pwd -P)"
  assert_eq "feature-x" "$branch" "expected promoted positional project to keep remaining operand"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_outside_promotion_rejects_branch_flag() {
  local fake_bin log

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -b develop; then
    fail "expected -b outside a project to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after outside -b"
}

test_project_arg_preserves_invoking_shell_cwd() {
  local repo start start_real fake_bin log after no_fzf_path

  repo="$TEST_TMPDIR/repo"
  start="$TEST_TMPDIR/start"
  make_git_repo "$repo"
  mkdir -p "$start"
  start_real="$(cd "$start" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  after="$(
    cd "$start" || exit 1
    TAW_FUNC_DIR="$REPO_ROOT/home/.local/share/zsh/functions" \
      PATH="$no_fzf_path" \
      TMUX= \
      EDITOR=vim \
      TAW_TMUX_LOG="$log" \
      zsh -fc 'fpath=("$TAW_FUNC_DIR" $fpath); autoload -U taw; taw "$@" || return; print -r -- "${PWD:A}"' taw -p "$repo"
  )" || fail "expected taw to succeed"

  assert_eq "$start_real" "$after" "expected taw to preserve invoking shell cwd"
}

test_project_arg_github_url_clones_and_opens_project() {
  local src dest fake_bin no_fzf_path log url branch worktree_real

  src="$TEST_TMPDIR/src"
  dest="$TEST_TMPDIR/cloned"
  url="https://example.invalid/repo.git"
  make_git_repo "$src"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  make_fake_git_url_clone "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  printf '%s\n\n' "$dest" | EDITOR=vim \
    TAW_FAKE_GIT_CLONE_SOURCE="$src" TAW_FAKE_GIT_CLONE_URL="$url" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR" -p "$url"

  branch="$(git -C "$dest" branch --show-current)"
  worktree_real="$(cd "$dest" && pwd -P)"
  assert_eq "main" "$branch" "expected -p URL to clone and open a normal repository"
  assert_exists "$dest/.git"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tcloned\t-n\t🏡 cloned'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_project_arg_url_allows_explicit_bare_clone() {
  local src dest fake_bin no_fzf_path log url branch

  src="$TEST_TMPDIR/src"
  dest="$TEST_TMPDIR/cloned"
  url="https://example.invalid/repo.git"
  make_git_repo "$src"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  make_fake_git_url_clone "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  printf '%s\nbare\n' "$dest" | EDITOR=vim \
    TAW_FAKE_GIT_CLONE_SOURCE="$src" TAW_FAKE_GIT_CLONE_URL="$url" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR" -p "$url"

  branch="$(git --git-dir "$dest/.git" symbolic-ref --quiet --short HEAD)"
  assert_eq "true" "$(git --git-dir "$dest/.git" rev-parse --is-bare-repository)" \
    "expected explicit bare clone selection to remain available"
  assert_eq "$branch" "$(git -C "$dest/.worktrees/$branch" branch --show-current)" \
    "expected explicit bare clone worktree under .worktrees"
}

test_project_arg_resolves_by_tmux_session_name() {
  local repo repo_real fake_bin log sessions no_fzf_path

  repo="$TEST_TMPDIR/session-repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'agent\t'"$repo_real"$'\n'

  EDITOR=vim TAW_FAKE_TMUX_HAS_SESSION=1 TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p agent

  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_contains "$log" $'has-session\t-t\t$1'
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\tsession-repo\t-c\t'"$repo_real"$'\tvim'
  assert_file_contains "$log" $'rename-window\t-t\t@1\tsession-repo'
}

test_project_arg_resolves_by_tmux_session_path_basename() {
  local repo repo_real fake_bin log sessions no_fzf_path

  repo="$TEST_TMPDIR/path-match"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'alpha\t'"$repo_real"$'\n'

  EDITOR=vim TAW_FAKE_TMUX_HAS_SESSION=1 TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p path-match

  assert_file_contains "$log" $'has-session\t-t\t$1'
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\tpath-match\t-c\t'"$repo_real"$'\tvim'
}

test_project_arg_exact_tmux_match_failure_does_not_fallback() {
  local fallback_repo fallback_real missing_path elsewhere fake_bin log sessions no_fzf_path

  fallback_repo="$TEST_TMPDIR/agent"
  missing_path="$TEST_TMPDIR/missing-agent"
  elsewhere="$TEST_TMPDIR/elsewhere"
  make_git_repo "$fallback_repo"
  fallback_real="$(cd "$fallback_repo" && pwd -P)"
  mkdir -p "$elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'agent\t'"$missing_path"$'\nalpha\t'"$fallback_real"$'\n'

  if printf 'y\nrepo\n' | EDITOR=vim TAW_FAKE_TMUX_HAS_SESSION=1 TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" -p agent; then
    fail "expected unusable exact tmux session to fail"
  fi

  assert_not_exists "$elsewhere/agent"
  assert_no_tmux_work_window "$log"
  assert_file_not_contains "$log" $'-c\t'"$fallback_real"
}

test_project_arg_unresolved_create_refusal_makes_no_mutation() {
  local repo repo_real fake_bin log sessions

  repo="$TEST_TMPDIR/other"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'alpha\t'"$repo_real"$'\n'

  if printf 'n\n' | PROJECTS_HOME= EDITOR=vim TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p missing; then
    fail "expected unresolved -p project refusal to fail"
  fi

  assert_not_exists "$TEST_TMPDIR/elsewhere/missing"
  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_not_contains "$log" $'new-session\t'
  assert_file_not_contains "$log" $'new-window\t'
}

test_project_arg_unresolved_rejects_invalid_create_kind() {
  local fake_bin log

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if printf 'y\ninvalid\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p missing; then
    fail "expected invalid create kind to fail"
  fi

  assert_no_tmux_work_window "$log"
}

test_unresolved_project_flag_creates_plain_repo_and_bare_projects() {
  local projects_home fake_bin no_fzf_path log plain_target plain_target_real repo_target repo_target_real bare_target branch worktree_real

  projects_home="$TEST_TMPDIR/projects"
  mkdir -p "$TEST_TMPDIR/elsewhere" "$projects_home"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  printf 'y\nplain\n' | PROJECTS_HOME="$projects_home" EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p plain-missing
  plain_target="$projects_home/plain-missing"
  assert_exists "$plain_target"
  plain_target_real="$(cd "$plain_target" && pwd -P)"
  assert_file_contains "$log" $'-c\t'"$plain_target_real"$'\tvim'

  rm -f "$log"
  printf 'y\nrepo\n' | PROJECTS_HOME="$projects_home" EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p repo-missing
  repo_target="$projects_home/repo-missing"
  assert_exists "$repo_target/.git"
  [[ -n "$(git -C "$repo_target" branch --show-current)" ]] || fail "expected created repo to have a current branch"
  repo_target_real="$(cd "$repo_target" && pwd -P)"
  assert_file_contains "$log" $'-c\t'"$repo_target_real"$'\tvim'

  rm -f "$log"
  printf 'y\nbare\n' | PROJECTS_HOME="$projects_home" EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p bare-missing
  bare_target="$projects_home/bare-missing"
  branch="$(git --git-dir "$bare_target/.git" symbolic-ref --quiet --short HEAD)"
  worktree_real="$(cd "$bare_target/.worktrees/$branch" && pwd -P)"
  assert_exists "$bare_target/.git"
  assert_exists "$bare_target/.worktrees/$branch"
  assert_eq "$branch" "$(git -C "$bare_target/.worktrees/$branch" branch --show-current)" "expected bare creation to open orphan worktree"
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_prompt_input_unresolved_creates_repo_project() {
  local fake_bin no_fzf_path log repo_real

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  repo_real="$TEST_TMPDIR/elsewhere/prompted-missing"
  printf '%s\ny\nrepo\n' "$repo_real" | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere"

  assert_exists "$repo_real/.git"
  repo_real="$(cd "$repo_real" && pwd -P)"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tprompted-missing\t-n\t🏡 prompted-missing\t-c\t'"$repo_real"$'\tvim'
}

test_outside_positional_unresolved_creates_repo_project() {
  local fake_bin no_fzf_path log repo_real

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  repo_real="$TEST_TMPDIR/elsewhere/missing"
  printf 'y\nrepo\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" "$repo_real"

  assert_exists "$repo_real/.git"
  repo_real="$(cd "$repo_real" && pwd -P)"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tmissing\t-n\t🏡 missing\t-c\t'"$repo_real"$'\tvim'
}

test_unresolved_branch_target_creates_worktree() {
  local kind target fake_bin log worktree_real

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  for kind in repo bare; do
    target="$TEST_TMPDIR/$kind"
    printf 'y\n%s\n' "$kind" | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$TEST_TMPDIR/elsewhere" -p "$target" -b feature/topic

    worktree_real="$(cd "$target/.worktrees/feature/topic" && pwd -P)"
    assert_eq "feature/topic" "$(git -C "$worktree_real" branch --show-current)" \
      "expected the requested branch in a managed worktree"
    assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
  done
}

test_unresolved_creation_rejects_checkout_shorthand_before_mkdir() {
  local caller fake_bin kind target

  caller="$TEST_TMPDIR/caller"
  make_git_repo "$caller"
  git -C "$caller" checkout -q --detach
  git -C "$caller" checkout -q main
  git -C "$caller" check-ref-format --branch '@{-1}' >/dev/null
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"

  for kind in repo bare; do
    target="$TEST_TMPDIR/$kind"
    if printf 'y\n%s\n' "$kind" | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$TEST_TMPDIR/tmux.log" \
      run_taw "$caller" -p "$target" -b '@{-1}'; then
      fail "expected $kind creation to reject checkout shorthand"
    fi
    assert_not_exists "$target"
  done
}

test_unresolved_project_creation_rejects_invalid_repo_and_bare_names_before_mkdir() {
  local fake_bin log repo_target bare_target

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  repo_target="$TEST_TMPDIR/elsewhere/repo-invalid"
  bare_target="$TEST_TMPDIR/elsewhere/bare-invalid"

  if printf 'y\nrepo\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$repo_target" -b 'bad..branch'; then
    fail "expected invalid repo branch to fail"
  fi
  assert_not_exists "$repo_target"

  rm -f "$log"
  if printf 'y\nbare\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$bare_target" 'bad..branch'; then
    fail "expected invalid bare worktree branch to fail"
  fi
  assert_not_exists "$bare_target"
}

test_url_clone_failure_does_not_prompt_create() {
  local src fake_bin no_fzf_path log

  src="$TEST_TMPDIR/src"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  make_git_repo "$src"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  make_fake_git_url_clone "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  if printf '%s\n\ny\nplain\n' "$TEST_TMPDIR/cloned" | EDITOR=vim \
    TAW_FAKE_GIT_CLONE_SOURCE="$src" TAW_FAKE_GIT_CLONE_URL="https://example.invalid/repo.git" TAW_FAKE_GIT_CLONE_FAIL=1 \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "https://example.invalid/repo.git"; then
    fail "expected clone failure to fail"
  fi

  assert_not_exists "$TEST_TMPDIR/elsewhere/https:"
  assert_not_exists "$TEST_TMPDIR/cloned"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after clone failure"
}

test_existing_file_and_broken_symlink_fail_without_create_prompt() {
  local fake_bin log file symlink target

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  file="$TEST_TMPDIR/elsewhere/existing-file"
  printf 'content\n' >"$file"
  if printf 'n\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$file"; then
    fail "expected existing file to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after existing file"

  rm -f "$log"
  target="$TEST_TMPDIR/elsewhere/missing"
  symlink="$TEST_TMPDIR/elsewhere/broken-link"
  ln -s "$target" "$symlink"
  if printf 'n\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$symlink"; then
    fail "expected broken symlink to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after broken symlink"
}

test_projects_home_file_and_broken_symlink_fail_without_create_prompt() {
  local projects_home elsewhere fake_bin log output file symlink target rc

  projects_home="$TEST_TMPDIR/projects"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$projects_home" "$elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  file="$projects_home/existing-file"
  printf 'content\n' >"$file"
  set +e
  output="$(printf 'y\nrepo\n' | PROJECTS_HOME="$projects_home" EDITOR=vim \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" -p existing-file 2>&1)"
  rc=$?
  set -e
  [[ $rc -ne 0 ]] || fail "expected PROJECTS_HOME file candidate to fail"
  assert_string_not_contains "$output" "Create project at"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after PROJECTS_HOME file"

  rm -f "$log"
  target="$projects_home/missing"
  symlink="$projects_home/broken-link"
  ln -s "$target" "$symlink"
  set +e
  output="$(printf 'y\nrepo\n' | PROJECTS_HOME="$projects_home" EDITOR=vim \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" -p broken-link 2>&1)"
  rc=$?
  set -e
  [[ $rc -ne 0 ]] || fail "expected PROJECTS_HOME broken symlink candidate to fail"
  assert_string_not_contains "$output" "Create project at"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after PROJECTS_HOME broken symlink"
}

test_creates_bare_worktree_from_positional_base_ref() {
  local project fake_bin log expected actual branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" fix/broken-feature develop

  branch="$(git -C "$project/.worktrees/fix/broken-feature" branch --show-current)"
  expected="$(git -C "$project" rev-parse develop)"
  actual="$(git -C "$project/.worktrees/fix/broken-feature" rev-parse HEAD)"
  worktree_real="$(cd "$project/.worktrees/fix/broken-feature" && pwd -P)"
  assert_eq "fix/broken-feature" "$branch" "expected worktree branch named after worktree path"
  assert_eq "$expected" "$actual" "expected worktree branch to start from positional base ref"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'rename-window\t-t\t@1\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"
}

test_creates_bare_worktree_from_positional_path_branch() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" fix/broken-feature

  branch="$(git -C "$project/.worktrees/fix/broken-feature" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/fix/broken-feature" && pwd -P)"
  assert_eq "fix/broken-feature" "$branch" "expected positional path to become the branch name"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_positional_worktree_supports_shell_equals_command() {
  local project fake_bin log worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" branch provisional-venues main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" -sh='ADDR=:8081 go run ./cmd/web' -- provisional-venues

  worktree_real="$(cd "$project/.worktrees/provisional-venues" && pwd -P)"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$worktree_real"$'\t~/.local/bin/codex-tmux'
  assert_file_contains "$log" $'split-window\t-v\t-P\t-F\t#{pane_id}\t-t\t%2\t-c\t'"$worktree_real"$'\tADDR=:8081 go run ./cmd/web'
}

test_shell_option_skips_existing_window_reuse() {
  local project fake_bin log worktree_real panes sessions

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" branch provisional-venues main
  git --git-dir "$project/.git" worktree add "$project/.worktrees/provisional-venues" provisional-venues >/dev/null 2>&1
  worktree_real="$(cd "$project/.worktrees/provisional-venues" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'@8\t'"$worktree_real"$'\n'
  sessions=$'project\t'"$worktree_real"$'\n'

  EDITOR=vim TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_PANES="$panes" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" -sh='ADDR=:8081 go run ./cmd/web' -- provisional-venues

  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_not_contains "$log" $'list-panes\t'
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\tprovisional-venues\t-c\t'"$worktree_real"$'\tvim'
  assert_file_contains "$log" $'split-window\t-v\t-P\t-F\t#{pane_id}\t-t\t%2\t-c\t'"$worktree_real"$'\tADDR=:8081 go run ./cmd/web'
}

test_positional_base_ref_overrides_named_branch() {
  local project fake_bin log expected actual

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" -b main feature-x develop; then
    fail "expected -b with positional operands to fail"
  fi

  [[ ! -f "$log" ]] || fail "expected tmux not to run after invalid bare operands"
}

test_supports_bare_child_not_named_git() {
  local project fake_bin log branch

  project="$(make_bare_wrapper "$TEST_TMPDIR" ".bare")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" feature-x develop

  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  assert_eq "feature-x" "$branch" "expected worktree branch from .bare repo"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
}

test_conventional_bare_clone_places_worktrees_outside_git_dir() {
  local bare project fake_bin log branch worktree_real expected actual

  bare="$(make_conventional_bare_clone "$TEST_TMPDIR" "project")"
  project="${bare%.git}"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$bare" feature-x develop

  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  expected="$(git --git-dir "$bare" rev-parse develop)"
  actual="$(git -C "$project/.worktrees/feature-x" rev-parse HEAD)"
  worktree_real="$(cd "$project/.worktrees/feature-x" && pwd -P)"
  assert_eq "feature-x" "$branch" "expected conventional bare clone worktree branch"
  assert_eq "$expected" "$actual" "expected worktree branch to start from positional base ref"
  assert_not_exists "$bare/feature-x"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_conventional_bare_worktree_detection_keeps_project_root() {
  local bare project fake_bin log branch worktree_real

  bare="$(make_conventional_bare_clone "$TEST_TMPDIR" "project")"
  project="${bare%.git}"
  git --git-dir "$bare" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$project/.worktrees/main" feature-x develop

  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/feature-x" && pwd -P)"
  assert_eq "feature-x" "$branch" "expected detected conventional bare project root"
  assert_not_exists "$TEST_TMPDIR/feature-x"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_project_without_worktree_opens_default_branch_worktree() {
  local project fake_bin log branch worktree_real no_fzf_path

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$project/.worktrees/main" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/main" && pwd -P)"
  assert_eq "main" "$branch" "expected bare project default branch worktree"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'set-window-option\t-t\t@1\tallow-rename\toff'
  assert_file_contains "$log" $'rename-window\t-t\t@1\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_local_origin_head_preserves_branch_name() {
  local project fake_bin no_fzf_path scenario branch

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  for scenario in alone competing; do
    project="$(make_bare_wrapper "$TEST_TMPDIR/$scenario" .git origin/topic)"
    if [[ "$scenario" == competing ]]; then
      git --git-dir "$project/.git" branch topic develop
      git --git-dir "$project/.git" branch main develop
    fi

    EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$project/tmux.log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$TEST_TMPDIR" -p "$project"

    branch="$(git -C "$project/.worktrees/origin/topic" symbolic-ref HEAD)"
    assert_eq "refs/heads/origin/topic" "$branch" "expected local origin/topic ($scenario)"
  done
}

test_bare_default_worktree_window_is_reused() {
  local project fake_bin log fzf_log branch worktree_real panes display sessions

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  worktree_real="$(cd "$project/.worktrees/main" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"
  panes=$'@8\t%8\t'"$worktree_real"$'\n'
  sessions=$'project\t'"$worktree_real"$'\n'

  EDITOR=vim TAW_FAKE_FZF_MATCH=main \
    TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_PANES="$panes" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"

  display="$(grep -F $'\tbranch\tmain\trefs/heads/main\t' "$fzf_log" | cut -f1)"
  assert_eq $'\e[36m+ main\e[0m' "$display" \
    "expected fzf to mark a branch assigned to a worktree"
  branch="$(git -C "$project/.worktrees/main" branch --show-current)"
  assert_eq "main" "$branch" "expected bare project default branch worktree"
  assert_file_contains "$log" $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}'
  assert_file_contains "$log" $'list-panes\t-s\t-t\t$1:\t-F\t#{window_id}\t#{pane_id}\t#{pane_current_path}'
  assert_file_contains "$log" $'select-window\t-t\t@8'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_contains "$log" $'attach-session\t-t\t$1'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'new-session\t'
  assert_file_not_contains "$log" $'split-window\t'
}

test_bare_project_without_default_falls_back_to_master() {
  local project fake_bin log branch worktree_real no_fzf_path

  project="$(make_bare_wrapper "$TEST_TMPDIR" ".git" "master")"
  git --git-dir "$project/.git" symbolic-ref HEAD refs/heads/missing
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$project/.worktrees/master" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/master" && pwd -P)"
  assert_eq "master" "$branch" "expected bare project to fall back to master"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_project_origin_head_only_creates_local_default_worktree() {
  local project fake_bin log branch worktree_real no_fzf_path

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" update-ref refs/remotes/origin/main refs/heads/main
  git --git-dir "$project/.git" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  git --git-dir "$project/.git" symbolic-ref HEAD refs/heads/missing
  git --git-dir "$project/.git" update-ref -d refs/heads/main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$project/.worktrees/main" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/main" && pwd -P)"
  assert_eq "main" "$branch" "expected origin/HEAD-only repo to create local main worktree"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_nonlocal_head_does_not_select_local_namesake() {
  local project fake_bin no_fzf_path

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" symbolic-ref HEAD refs/remotes/origin/develop
  git --git-dir "$project/.git" update-ref refs/heads/trunk refs/heads/main
  git --git-dir "$project/.git" update-ref refs/remotes/origin/trunk refs/heads/trunk
  git --git-dir "$project/.git" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$TEST_TMPDIR/tmux.log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR" -p "$project"

  assert_eq "trunk" "$(git -C "$project/.worktrees/trunk" branch --show-current)" \
    "expected origin/HEAD to win over local develop"
}

test_bare_picker_preserves_custom_head_default() {
  local project worktree fake_bin no_fzf_path log default_commit

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" update-ref refs/heads/trunk refs/heads/develop
  default_commit="$(git --git-dir "$project/.git" rev-parse trunk)"
  git --git-dir "$project/.git" symbolic-ref HEAD refs/heads/trunk
  worktree="$project/.worktrees/feature/from-trunk"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/from-trunk \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$project" --mode=branch

  assert_eq "$default_commit" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected a bare custom HEAD to remain the picker default"
}

test_bare_picker_lists_deduped_branches() {
  local project fake_bin log fzf_log main_count remote_count

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  git --git-dir "$project/.git" update-ref refs/remotes/origin/main refs/heads/develop
  git --git-dir "$project/.git" remote add fork "$TEST_TMPDIR/fork.git"
  git --git-dir "$project/.git" update-ref refs/remotes/fork/remote-only refs/heads/main
  git --git-dir "$project/.git" update-ref refs/remotes/origin/remote-only refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=$'remote-only\tbranch' TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"

  main_count="$(grep -F $'\tbranch\tmain\trefs/heads/main\t' "$fzf_log" | wc -l | tr -d ' ')"
  remote_count="$(grep -F $'remote-only\e[0m\tbranch' "$fzf_log" | wc -l | tr -d ' ')"
  assert_eq "1" "$main_count" "expected assigned local main to suppress remote duplicates"
  assert_eq "1" "$remote_count" "expected duplicate remote branches to dedupe to one picker row"
  assert_file_contains "$fzf_log" \
    $'  \e[31mremote-only\e[0m\tbranch\tremote-only\trefs/remotes/origin/remote-only\t'
  assert_file_not_contains "$fzf_log" $'origin/main'
  assert_file_not_contains "$fzf_log" $'fork/remote-only'
}

test_bare_picker_remote_branch_creates_local_worktree() {
  local project fake_bin log branch worktree_real expected actual

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  git --git-dir "$project/.git" update-ref refs/remotes/origin/feature/remote refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=$'feature/remote\tbranch' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$project/.worktrees/feature/remote" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/feature/remote" && pwd -P)"
  expected="$(git --git-dir "$project/.git" rev-parse refs/remotes/origin/feature/remote)"
  actual="$(git -C "$project/.worktrees/feature/remote" rev-parse HEAD)"
  assert_eq "feature/remote" "$branch" "expected remote picker branch to create local branch"
  assert_eq "$expected" "$actual" "expected remote picker branch to start from remote ref"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_picker_prefers_origin_for_duplicate_remotes() {
  local project fake_bin log expected actual

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  git --git-dir "$project/.git" remote add fork "$TEST_TMPDIR/fork.git"
  git --git-dir "$project/.git" update-ref refs/remotes/fork/remote-choice refs/heads/main
  git --git-dir "$project/.git" update-ref refs/remotes/origin/remote-choice refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=$'remote-choice\tbranch' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"

  expected="$(git --git-dir "$project/.git" rev-parse refs/remotes/origin/remote-choice)"
  actual="$(git -C "$project/.worktrees/remote-choice" rev-parse HEAD)"
  assert_eq "$expected" "$actual" "expected duplicate remote branch to prefer origin"
}

test_bare_picker_strips_slash_remote_names() {
  local project fake_bin log expected actual branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  git --git-dir "$project/.git" remote add "foo/bar" "$TEST_TMPDIR/remote.git"
  git --git-dir "$project/.git" update-ref refs/remotes/foo/bar/topic refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=$'topic\tbranch' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$project/.worktrees/topic" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/topic" && pwd -P)"
  expected="$(git --git-dir "$project/.git" rev-parse refs/remotes/foo/bar/topic)"
  actual="$(git -C "$project/.worktrees/topic" rev-parse HEAD)"
  assert_eq "topic" "$branch" "expected slash remote name to be stripped from branch"
  assert_eq "$expected" "$actual" "expected slash remote branch to start from full remote ref"
  assert_not_exists "$project/bar/topic"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_picker_cancel_returns_success_without_tmux() {
  local project fake_bin log

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_CANCEL=1 TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after fzf cancellation"
}

test_bare_picker_without_fzf_falls_back_to_default_worktree() {
  local project fake_bin log branch worktree_real no_fzf_path

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$project/.worktrees/main" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/main" && pwd -P)"
  assert_eq "main" "$branch" "expected bare picker fallback to open default worktree"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_picker_error_fails_without_tmux() {
  local project

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  assert_automatic_picker_errors_stop_before_tmux "$TEST_TMPDIR" -p "$project"
}

test_bare_remote_only_branch_sets_upstream_tracking() {
  local project fake_bin log branch upstream_ref worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" -b feature/foo

  branch="$(git -C "$project/.worktrees/feature/foo" branch --show-current)"
  upstream_ref="$(git -C "$project/.worktrees/feature/foo" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  worktree_real="$(cd "$project/.worktrees/feature/foo" && pwd -P)"
  assert_eq "feature/foo" "$branch" "expected bare remote-only branch to create local branch"
  assert_eq "origin/feature/foo" "$upstream_ref" "expected bare remote-only branch tracking"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_zero_worktree_uses_head_branch_when_no_refs_exist() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" update-ref -d refs/heads/main
  git --git-dir "$project/.git" update-ref -d refs/heads/develop
  git --git-dir "$project/.git" symbolic-ref HEAD refs/heads/missing
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$project/.worktrees/missing" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/missing" && pwd -P)"
  assert_eq "missing" "$branch" "expected orphan worktree branch to use HEAD symbolic-ref"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_zero_worktree_fails_when_refs_exist_but_no_default_resolves() {
  local project fake_bin log

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" branch topic develop
  git --git-dir "$project/.git" update-ref -d refs/heads/main
  git --git-dir "$project/.git" update-ref -d refs/heads/develop
  git --git-dir "$project/.git" symbolic-ref HEAD refs/heads/missing
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"; then
    fail "expected bare project with unresolved refs to fail"
  fi

  assert_not_exists "$project/.worktrees/missing"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after unresolved bare default"
}

test_bare_zero_worktree_fails_when_only_tag_ref_exists() {
  local project fake_bin log

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" tag release main
  git --git-dir "$project/.git" update-ref -d refs/heads/main
  git --git-dir "$project/.git" update-ref -d refs/heads/develop
  git --git-dir "$project/.git" symbolic-ref HEAD refs/heads/missing
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"; then
    fail "expected bare project with only a tag ref to fail"
  fi

  assert_not_exists "$project/.worktrees/missing"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after tag-only bare default"
}

test_bare_project_named_branch_without_worktree_opens_branch_worktree() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" -b develop

  branch="$(git -C "$project/.worktrees/develop" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/develop" && pwd -P)"
  assert_eq "develop" "$branch" "expected bare -b to open branch worktree"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_explicit_bare_worktree_subdir_with_branch_opens_project_root_worktree() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/main" main >/dev/null 2>&1
  git --git-dir "$project/.git" branch feature-x main
  mkdir -p "$project/.worktrees/main/src"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project/.worktrees/main/src" -b feature-x

  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/feature-x" && pwd -P)"
  assert_eq "feature-x" "$branch" "expected bare worktree subdir -b to target project root"
  assert_not_exists "$project/.worktrees/main/src/feature-x"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_explicit_bare_worktree_subdir_without_operands_opens_containing_worktree_root() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/develop" develop >/dev/null 2>&1
  mkdir -p "$project/.worktrees/develop/src"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project/.worktrees/develop/src"

  branch="$(git -C "$project/.worktrees/develop" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/develop" && pwd -P)"
  assert_eq "develop" "$branch" "expected explicit bare subdir to open containing worktree"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project\t-c\t'"$worktree_real"$'\tvim'
}

test_explicit_bare_worktree_root_without_operands_opens_containing_worktree_root() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$project/.worktrees/develop" develop >/dev/null 2>&1
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project/.worktrees/develop"

  branch="$(git -C "$project/.worktrees/develop" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/develop" && pwd -P)"
  assert_eq "develop" "$branch" "expected explicit bare worktree root to open itself"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project\t-c\t'"$worktree_real"$'\tvim'
}

test_bare_branch_picker_opens_existing_default_branch_worktree() {
  local project fake_bin log branch existing_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" worktree add "$TEST_TMPDIR/main-existing" main >/dev/null 2>&1
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=main \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project"

  branch="$(git -C "$TEST_TMPDIR/main-existing" branch --show-current)"
  existing_real="$(cd "$TEST_TMPDIR/main-existing" && pwd -P)"
  assert_eq "main" "$branch" "expected accepted existing worktree to stay on main"
  assert_not_exists "$project/.worktrees/main"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$existing_real"$'\tvim'
}

test_managed_worktree_destinations_reject_redirected_creation() {
  local repo="$TEST_TMPDIR/repo" bare="$TEST_TMPDIR/bare" outside="$TEST_TMPDIR/outside"
  local fake_bin log="$TEST_TMPDIR/tmux.log" error="$TEST_TMPDIR/error"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_git_repo "$repo"
  mkdir -p "$outside" "$bare/.worktrees"
  git init -q --bare -b feature/start "$bare/.git"
  ln -s "$outside" "$repo/.worktrees"
  ln -s "$outside" "$bare/.worktrees/feature"

  if TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$repo" -b develop 2>"$error"; then
    fail "expected redirected named worktree to fail"
  fi
  assert_file_contains "$error" "worktree path must stay under .worktrees"
  assert_not_exists "$outside/develop"

  if TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$bare" 2>"$error"; then
    fail "expected redirected orphan worktree to fail"
  fi
  assert_file_contains "$error" "worktree path must stay under .worktrees"
  assert_not_exists "$outside/start"
  [[ ! -f "$log" ]] || fail "expected no tmux calls for rejected destinations"
}

test_managed_worktree_destinations_reuse_registered_external_branch() {
  local repo="$TEST_TMPDIR/repo" linked="$TEST_TMPDIR/linked"
  local fake_bin log="$TEST_TMPDIR/tmux.log"

  make_git_repo "$repo"
  git -C "$repo" worktree add -q "$linked" develop
  ln -s "$linked" "$repo/.worktrees"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$repo" -b develop

  assert_not_exists "$repo/.worktrees/develop"
  assert_file_contains "$log" $'-c\t'"$(cd "$linked" && pwd -P)"$'\tvim'
}

test_bare_project_branch_with_slash_creates_nested_worktree() {
  local project fake_bin log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" branch "feature/nested" main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" -b "feature/nested"

  branch="$(git -C "$project/.worktrees/feature/nested" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/feature/nested" && pwd -P)"
  assert_eq "feature/nested" "$branch" "expected branch with slash to create nested worktree"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_project_local_slash_base_ref_stays_local() {
  local project fake_bin log branch expected actual worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git --git-dir "$project/.git" branch "feature/base" develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" fix/broken-feature "feature/base"

  branch="$(git -C "$project/.worktrees/fix/broken-feature" branch --show-current)"
  expected="$(git --git-dir "$project/.git" rev-parse feature/base)"
  actual="$(git -C "$project/.worktrees/fix/broken-feature" rev-parse HEAD)"
  worktree_real="$(cd "$project/.worktrees/fix/broken-feature" && pwd -P)"
  assert_eq "fix/broken-feature" "$branch" "expected local slash base to create the requested path branch"
  assert_eq "$expected" "$actual" "expected local slash base to be used as the start point"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_bare_project_invalid_branch_does_not_create_parent_dirs() {
  local project fake_bin log

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" -b "../outside/foo"; then
    fail "expected invalid bare branch to fail"
  fi
  assert_not_exists "$TEST_TMPDIR/outside"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after invalid bare branch"
}

test_bare_project_relative_worktree_escape_is_rejected() {
  local project fake_bin log

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" "../outside/foo"; then
    fail "expected relative bare worktree escape to fail"
  fi
  assert_not_exists "$TEST_TMPDIR/outside"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after escaping bare worktree path"
}

test_bare_project_absolute_worktree_path_must_stay_under_wrapper() {
  local project fake_bin log branch absolute_under outside_target worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  absolute_under="$project/.worktrees/fix/broken-feature"
  outside_target="$TEST_TMPDIR/project-other/fix/broken-feature"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" "$absolute_under"
  branch="$(git -C "$absolute_under" branch --show-current)"
  worktree_real="$(cd "$absolute_under" && pwd -P)"
  assert_eq "fix/broken-feature" "$branch" "expected absolute path under wrapper to derive relative branch"
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'

  rm -f "$log"
  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" "$outside_target"; then
    fail "expected absolute bare worktree path outside wrapper to fail"
  fi
  assert_not_exists "$outside_target"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after absolute worktree path outside wrapper"
}

test_bare_project_dot_segment_worktree_paths_are_rejected() {
  local project fake_bin log input log_name

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"

  for input in "../outside/foo" "fix/../broken-feature" "fix/./broken-feature"; do
    log_name="${input//[^[:alnum:]]/_}"
    log="$TEST_TMPDIR/tmux-$log_name.log"
    if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$TEST_TMPDIR" -p "$project" "$input"; then
      fail "expected bare worktree path with dot segment to fail: $input"
    fi
    assert_not_exists "$project/broken-feature"
    assert_not_exists "$project/fix"
    assert_not_exists "$TEST_TMPDIR/outside"
    [[ ! -f "$log" ]] || fail "expected tmux not to run after dot-segment worktree path: $input"
  done
}

test_normal_repo_checks_out_branch_from_single_positional() {
  local repo worktree_real fake_bin log branch

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" branch feature-x develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" feature-x

  worktree_real="$(cd "$repo/.worktrees/feature-x" && pwd -P)"
  branch="$(git -C "$worktree_real" branch --show-current)"
  assert_eq "feature-x" "$branch" "expected single positional to open a managed worktree"
  assert_eq "main" "$(git -C "$repo" branch --show-current)" \
    "expected the primary worktree branch to remain unchanged"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$worktree_real"$'\tvim'
}

test_normal_repo_single_positional_tracks_remote_only_branch() {
  local repo worktree fake_bin log upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" feature/foo

  worktree="$repo/.worktrees/feature/foo"
  upstream_ref="$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq "feature/foo" "$(git -C "$worktree" branch --show-current)" \
    "expected positional remote-only branch to create a local branch"
  assert_eq "origin/feature/foo" "$upstream_ref" \
    "expected positional remote-only branch tracking"
  assert_eq "$(git -C "$repo" rev-parse develop)" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected positional branch to start from the remote commit"
  assert_eq "main" "$(git -C "$repo" branch --show-current)" \
    "expected the primary worktree branch to remain unchanged"
}

test_normal_repo_positional_remote_branch_preserves_narrow_fetch_refspec() {
  local repo worktree fake_bin log refspec

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" config --unset-all remote.origin.fetch
  refspec='+refs/heads/feature/foo:refs/remotes/origin/feature/foo'
  git -C "$repo" config --add remote.origin.fetch "$refspec"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" feature/foo

  worktree="$repo/.worktrees/feature/foo"
  assert_eq "$refspec" "$(git -C "$repo" config --get-all remote.origin.fetch)" \
    "expected a narrow fetch refspec to remain unchanged"
  assert_eq "origin/feature/foo" \
    "$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})" \
    "expected the new branch to track the remote branch"
}

test_normal_repo_positional_remote_branch_preserves_multiple_fetch_refspecs() {
  local repo worktree fake_bin log before

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" config --unset-all remote.origin.fetch
  git -C "$repo" config --add remote.origin.fetch \
    '+refs/heads/feature/foo:refs/remotes/origin/feature/foo'
  git -C "$repo" config --add remote.origin.fetch \
    '+refs/heads/release/*:refs/remotes/origin/release/*'
  before="$(git -C "$repo" config --get-all remote.origin.fetch)"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" feature/foo

  worktree="$repo/.worktrees/feature/foo"
  assert_eq "$before" "$(git -C "$repo" config --get-all remote.origin.fetch)" \
    "expected multiple fetch refspecs to remain unchanged"
  assert_eq "origin/feature/foo" \
    "$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})" \
    "expected the new branch to track the remote branch"
  assert_file_contains "$log" $'new-session\t'
}

test_normal_repo_positional_remote_branch_adds_missing_fetch_refspec() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" config --unset-all remote.origin.fetch
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" feature/foo

  assert_eq '+refs/heads/*:refs/remotes/origin/*' \
    "$(git -C "$repo" config --get-all remote.origin.fetch)" \
    "expected a missing fetch refspec to receive the default"
  assert_eq "origin/feature/foo" \
    "$(git -C "$repo/.worktrees/feature/foo" rev-parse \
      --abbrev-ref --symbolic-full-name @{u})" \
    "expected the new branch to track the remote branch"
}

test_normal_repo_remote_prefixed_positional_uses_resolved_branch() {
  local repo worktree fake_bin log output upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  output="$(
    EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$repo" -p "$repo" origin/feature/foo 2>&1
  )"

  worktree="$repo/.worktrees/feature/foo"
  upstream_ref="$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq "feature/foo" "$(git -C "$worktree" branch --show-current)" \
    "expected the resolved remote branch name locally"
  assert_eq "origin/feature/foo" "$upstream_ref" \
    "expected the resolved local branch to track origin"
  assert_eq "$(git -C "$repo" rev-parse develop)" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected the resolved local branch to start from the remote commit"
  assert_not_exists "$repo/.worktrees/origin/feature/foo"
  if git -C "$repo" show-ref --verify --quiet refs/heads/origin/feature/foo; then
    fail "expected no remote-prefixed local branch"
  fi
  assert_string_not_contains "$output" "ambiguous"
}

test_normal_repo_positional_missing_configured_remote_ref_fails() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" origin/topic; then
    fail "expected missing configured remote ref to fail"
  fi

  assert_not_exists "$repo/.worktrees/origin/topic"
  if git -C "$repo" show-ref --verify --quiet refs/heads/origin/topic; then
    fail "expected no local branch shadowing a configured remote"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after missing remote ref"
}

test_normal_repo_positional_rejects_refs_remotes_prefix() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" refs/remotes/origin/topic; then
    fail "expected refs/remotes positional input to fail"
  fi

  assert_not_exists "$repo/.worktrees/refs/remotes/origin/topic"
  if git -C "$repo" show-ref --verify --quiet refs/heads/refs/remotes/origin/topic; then
    fail "expected no local branch for refs/remotes positional input"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after rejected remote syntax"
}

test_positional_branch_uses_local_head_named_like_remote_ref() {
  local repo="$TEST_TMPDIR/repo" fake_bin worktree
  worktree="$repo/.worktrees/new-topic"
  make_git_repo "$repo"
  git -C "$repo" checkout -qb refs/remotes/origin/topic main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$TEST_TMPDIR/tmux.log" \
    run_taw "$repo" -p "$repo" new-topic

  assert_eq "refs/heads/new-topic" "$(git -C "$worktree" symbolic-ref HEAD)"
  assert_eq "$(git -C "$repo" rev-parse HEAD)" "$(git -C "$worktree" rev-parse HEAD)"
  assert_eq "" "$(git -C "$worktree" for-each-ref --format='%(upstream)' refs/heads/new-topic)"
}

test_normal_repo_positional_unresolved_slash_branch_uses_head() {
  local repo worktree fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" feature/new

  worktree="$repo/.worktrees/feature/new"
  assert_eq "feature/new" "$(git -C "$worktree" branch --show-current)" \
    "expected an ordinary unresolved slash branch to remain creatable"
  assert_eq "$(git -C "$repo" rev-parse main)" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected an ordinary unresolved slash branch to start from HEAD"
}

test_normal_repo_rejects_two_positional_operands() {
  local repo fake_bin log worktree

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" feature-x develop

  worktree="$repo/.worktrees/feature-x"
  assert_eq "feature-x" "$(git -C "$worktree" branch --show-current)" \
    "expected the first positional to name the worktree branch"
  assert_eq "$(git -C "$repo" rev-parse develop)" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected the second positional to provide the base ref"
}

test_rejects_managed_paths_in_primary_checkout() {
  local repo fake_bin log output branch status

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  mkdir -p "$repo/.worktrees/develop"
  git -C "$repo" branch feature-x
  ln -s "$repo" "$repo/.worktrees/feature-x"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  output="$TEST_TMPDIR/taw.log"

  for branch in develop feature-x; do
    status=0
    printf 'y\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$repo" -p "$repo" -b "$branch" >"$output" 2>&1 || status=$?

    assert_eq "main" "$(git -C "$repo" branch --show-current)" \
      "expected the primary checkout to stay on main when opening $branch"
    assert_eq 1 "$status" "expected invalid worktree path for $branch to fail: $(cat "$output")"
    if [[ "$branch" == feature-x ]]; then
      assert_file_contains "$output" "worktree path must stay under .worktrees:"
    else
      assert_file_contains "$output" "worktree path is not a linked worktree root:"
    fi
    assert_file_not_contains "$output" "switch to $branch?"
    [[ ! -f "$log" ]] || fail "expected tmux not to run for $branch"
  done

  [[ -d "$repo/.worktrees/develop" ]] || fail "expected the existing directory to remain"
  [[ -L "$repo/.worktrees/feature-x" ]] || fail "expected the existing symlink to remain"
}

test_rejects_unrelated_git_repo_at_worktree_path() {
  local project fake_bin log unrelated

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  unrelated="$project/.worktrees/feature-x"
  make_git_repo "$unrelated"
  git -C "$unrelated" checkout -qb feature-x
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" feature-x; then
    fail "expected unrelated git repo at worktree path to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run for unrelated git repo"
}

test_rejects_empty_required_command_values() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -agent=; then
    fail "expected empty -agent= to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after empty -agent="

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -ed=; then
    fail "expected empty -ed= to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after empty -ed="
}

test_existing_worktree_branch_switch_prompts() {
  local project fake_bin log branch

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git -C "$project" branch feature-x develop
  git -C "$project" worktree add -b other "$project/.worktrees/feature-x" main >/dev/null 2>&1
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if printf 'n\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" feature-x develop; then
    fail "expected taw to fail when the branch switch is declined"
  fi
  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  assert_eq "other" "$branch" "expected existing worktree to stay on its original branch"
  assert_not_exists "$log"

  printf 'y\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" feature-x develop

  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  assert_eq "feature-x" "$branch" "expected existing worktree to switch after confirmation"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
}

test_existing_normal_worktree_remote_branch_preserves_fetch_refspecs() {
  local repo worktree fake_bin log before

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/feature/foo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" config --unset-all remote.origin.fetch
  git -C "$repo" config --add remote.origin.fetch \
    '+refs/heads/feature/foo:refs/remotes/origin/feature/foo'
  git -C "$repo" config --add remote.origin.fetch \
    '+refs/heads/release/*:refs/remotes/origin/release/*'
  before="$(git -C "$repo" config --get-all remote.origin.fetch)"
  git -C "$repo" update-ref refs/remotes/origin/feature/foo refs/heads/develop
  mkdir -p "$repo/.worktrees/feature"
  git -C "$repo" worktree add -q --detach "$worktree" main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  printf 'y\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b feature/foo

  assert_eq "$before" "$(git -C "$repo" config --get-all remote.origin.fetch)" \
    "expected branch switching to preserve multiple fetch refspecs"
  assert_eq "feature/foo" "$(git -C "$worktree" branch --show-current)" \
    "expected the existing worktree to switch branches"
  assert_eq "origin/feature/foo" \
    "$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})" \
    "expected the switched branch to track the remote branch"
  assert_file_contains "$log" $'new-session\t'
}

test_existing_worktree_without_base_uses_project_head() {
  local project fake_bin log expected actual branch

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  git -C "$project" branch other develop
  git -C "$project" worktree add "$project/.worktrees/feature-x" other >/dev/null 2>&1
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  printf 'y\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR" -p "$project" feature-x

  branch="$(git -C "$project/.worktrees/feature-x" branch --show-current)"
  expected="$(git -C "$project" rev-parse HEAD)"
  actual="$(git -C "$project/.worktrees/feature-x" rev-parse HEAD)"
  assert_eq "feature-x" "$branch" "expected existing worktree to switch to basename branch"
  assert_eq "$expected" "$actual" "expected missing basename branch to start from project HEAD"
}

test_rejects_empty_project_and_branch_values() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p ""; then
    fail "expected empty -p value to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after empty -p value"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p=; then
    fail "expected empty -p= value to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after empty -p= value"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b ""; then
    fail "expected empty -b value to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after empty -b value"

  if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -p "$repo" -b=; then
    fail "expected empty -b= value to fail"
  fi
  [[ ! -f "$log" ]] || fail "expected tmux not to run after empty -b= value"
}

test_prompts_for_existing_repo_when_not_inside_git() {
  local repo fake_bin log no_fzf_path

  repo="$TEST_TMPDIR/a path\with spaces/repo"
  make_git_repo "$repo"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  printf '%s\n' "$repo" | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere"

  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo'
}

test_debug_option_prints_state_snapshot() {
  local repo fake_bin log output no_fzf_path

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  output="$(EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --debug -p "$repo" 2>&1)"

  if ! grep -F "taw debug: before project resolution" <<<"$output" >/dev/null; then
    fail "expected --debug to print state before project resolution"
  fi
  if ! grep -F "taw debug: before tmux window" <<<"$output" >/dev/null; then
    fail "expected --debug to print state before tmux window"
  fi
  if ! grep -F "_taw_project_arg='$repo'" <<<"$output" >/dev/null; then
    fail "expected --debug output to include taw project arg"
  fi
}

test_prompted_project_resolves_from_projects_home() {
  local projects_home repo repo_real fake_bin log no_fzf_path

  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/foo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  printf 'foo\n' | PROJECTS_HOME="$projects_home" EDITOR=vim \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$TEST_TMPDIR/elsewhere"

  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tfoo\t-n\t🏡 foo\t-c\t'"$repo_real"$'\tvim'
}

test_non_git_child_under_bare_wrapper_prompts_for_project() {
  local wrapper_root project scratch repo repo_real fake_bin no_fzf_path log

  wrapper_root="$TEST_TMPDIR/wrapper"
  project="$(make_bare_wrapper "$wrapper_root")"
  scratch="$project/scratch"
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  mkdir -p "$scratch"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  printf '%s\n' "$repo" | EDITOR=vim \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$scratch"

  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$repo_real"$'\tvim'
  assert_file_not_contains "$log" $'-s\tproject'
  assert_not_exists "$project/.worktrees/main"
}

test_non_git_parent_with_bare_wrapper_child_prompts_for_project() {
  local parent project repo repo_real fake_bin no_fzf_path log

  parent="$TEST_TMPDIR/parent"
  project="$(make_bare_wrapper "$parent")"
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  printf '%s\n' "$repo" | EDITOR=vim \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$parent"

  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$repo_real"$'\tvim'
  assert_file_not_contains "$log" $'-s\tproject'
  assert_not_exists "$project/.worktrees/main"
}

test_current_bare_wrapper_auto_detects_without_prompt() {
  local project fake_bin no_fzf_path log branch worktree_real

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$project"

  branch="$(git -C "$project/.worktrees/main" branch --show-current)"
  worktree_real="$(cd "$project/.worktrees/main" && pwd -P)"
  assert_eq "main" "$branch" "expected current bare wrapper to auto-detect"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project'
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_empty_prompt_selects_project_from_tmux_sessionizer_config() {
  local xdg projects_home repo repo_real elsewhere fake_bin log fzf_log no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_MATCH="$repo" TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 TAW_FAKE_FZF_FAIL_ON_SECOND=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere"

  assert_file_contains "$fzf_log" "$repo"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$repo_real"$'\tvim'
}

test_empty_project_prompt_mentions_fzf() {
  local fake_bin
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  mkdir -p "$TEST_TMPDIR/home" "$TEST_TMPDIR/elsewhere"
  cd "$TEST_TMPDIR/elsewhere" || return 1
  HOME="$TEST_TMPDIR/home" PATH="$fake_bin:$PATH" TAW_TMUX_LOG="$TEST_TMPDIR/tmux.log" \
    zsh -fc '
      unset TMUX
      zmodload zsh/zpty || exit 1
      fpath=("$1" $fpath)
      autoload -Uz taw
      zpty -b worker taw || exit 1
      trap "zpty -d worker" EXIT
      output=
      for ((attempt = 0; attempt < 100; attempt++)); do
        chunk=
        zpty -r worker chunk
        output+=$chunk
        [[ "$output" == *"empty opens fzf"* ]] && exit 0
        sleep 0.05
      done
      print -ru2 -- "Missing fzf hint in project prompt: $output"
      exit 1
    ' _ "$REPO_ROOT/home/.local/share/zsh/functions"
}

test_project_picker_uses_zsh_directory_traversal() {
  local xdg projects_home extra_home external_home elsewhere fake_bin
  local log fzf_log find_log

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  extra_home="$TEST_TMPDIR/extra"
  external_home="$TEST_TMPDIR/external"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home/visible/nested/too-deep" \
    "$projects_home/visible/.git/ignored" "$projects_home/.hidden" \
    "$extra_home/one/two" "$external_home/linked/child" "$elsewhere"
  ln -s "$external_home/linked" "$projects_home/link"
  {
    printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home"
    printf 'TS_MAX_DEPTH=2\n'
    printf 'TS_EXTRA_SEARCH_PATHS=("%s:1")\n' "$extra_home"
  } >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  cat >"$fake_bin/find" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

: "${TAW_FIND_LOG:?}"
printf 'called\n' >"$TAW_FIND_LOG"
exit 99
EOF
  chmod +x "$fake_bin/find"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"
  find_log="$TEST_TMPDIR/find.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_CANCEL=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FIND_LOG="$find_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" --pick-project

  assert_file_contains "$fzf_log" "$projects_home/visible"
  assert_file_contains "$fzf_log" "$projects_home/visible/nested"
  assert_file_contains "$fzf_log" "$projects_home/.hidden"
  assert_file_contains "$fzf_log" "$extra_home/one"
  assert_file_not_contains "$fzf_log" "$projects_home/visible/nested/too-deep"
  assert_file_not_contains "$fzf_log" "$projects_home/visible/.git"
  assert_file_not_contains "$fzf_log" "$projects_home/link"
  assert_file_not_contains "$fzf_log" "$extra_home/one/two"
  assert_not_exists "$find_log"
}

test_session_picker_abbreviates_named_directory_paths() {
  local xdg homes test_home external_root target target_real elsewhere fake_bin
  local log fzf_log

  xdg="$TEST_TMPDIR/xdg"
  homes="$TEST_TMPDIR/homes"
  test_home="$homes/nathan"
  external_root="$TEST_TMPDIR/external"
  target="$test_home/Code/portables"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$target/nested" \
    "$external_root/plain" "$elsewhere"
  mkdir -p "$test_home/.config/zsh"
  printf '%s\n' \
    'hash -d Code="$HOME/Code"' \
    'hash -d portables="$HOME/Code/portables"' >"$test_home/.config/zsh/named-dirs.zsh"
  {
    printf 'TS_SEARCH_PATHS=("%s:4")\n' "$homes"
    printf 'TS_EXTRA_SEARCH_PATHS=("%s:1")\n' "$external_root"
  } >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  target_real="$(cd "$target" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  HOME="$test_home" XDG_CONFIG_HOME="$xdg" EDITOR=vim \
    TAW_FAKE_TMUX_SESSIONS= TAW_FAKE_FZF_MATCH=$'~portables\tpath' \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" run_taw "$elsewhere" --mode=session

  assert_file_contains "$fzf_log" $'~\tpath\t'"$test_home"
  assert_file_contains "$fzf_log" $'~Code\tpath\t'"$test_home/Code"
  assert_file_contains "$fzf_log" $'~portables\tpath\t'"$target"
  assert_file_contains "$fzf_log" $'~portables/nested\tpath\t'"$target/nested"
  assert_file_contains "$fzf_log" "$external_root/plain"$'\tpath\t'"$external_root/plain"
  assert_file_not_contains "$fzf_log" "$target"$'\tpath\t'
  assert_file_contains "$log" $'-c\t'"$target_real"$'\tvim'
}

test_session_picker_works_without_named_directory_file() {
  local xdg test_home search_root target elsewhere fake_bin log fzf_log

  xdg="$TEST_TMPDIR/xdg"
  test_home="$TEST_TMPDIR/home"
  search_root="$TEST_TMPDIR/search"
  target="$search_root/target"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$test_home" "$target" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s:1")\n' "$search_root" \
    >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  HOME="$test_home" XDG_CONFIG_HOME="$xdg" EDITOR=vim \
    TAW_FAKE_TMUX_SESSIONS= TAW_FAKE_FZF_CANCEL=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" run_taw "$elsewhere" --mode=session

  assert_file_contains "$fzf_log" "$target"$'\tpath\t'"$target"
  assert_no_tmux_work_window "$log"
}

test_project_picker_skips_control_characters_in_discovered_paths() {
  local xdg projects_home unsafe_project safe_project safe_real elsewhere
  local fake_bin no_fzf_path log fzf_log

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  unsafe_project="$projects_home/unsafe"$'\n'"project"
  safe_project="$projects_home/safe"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$unsafe_project"
  make_git_repo "$safe_project"
  safe_real="$(cd "$safe_project" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_MATCH="$safe_project" \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --pick-project

  assert_file_contains "$fzf_log" "$safe_project"
  assert_file_not_contains "$fzf_log" unsafe
  assert_file_contains "$log" $'-c\t'"$safe_real"$'\tvim'
}

test_project_picker_rejects_control_characters_in_tmux_sessions() {
  local xdg empty_search session_path elsewhere fake_bin log output sessions

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  session_path="$TEST_TMPDIR/session-path"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$session_path" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$7\tunsafe\tname\t'"$session_path"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  if output="$(XDG_CONFIG_HOME="$xdg" EDITOR=vim \
    TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" --pick-project 2>&1)"; then
    fail "expected project picker to reject a tab in a tmux session name"
  fi

  assert_string_contains "$output" "tmux returned invalid session metadata"
  assert_no_tmux_work_window "$log"
}

test_project_picker_rejects_shifted_dashboard_marker() {
  local xdg empty_search session_path elsewhere fake_bin log output sessions

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  session_path="$TEST_TMPDIR/session-path"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$session_path" \
    "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$7\tordinary\t'"$session_path"$'\t1\t\t__taw_picker_end__'
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  if output="$(XDG_CONFIG_HOME="$xdg" EDITOR=vim \
    TAW_FAKE_TMUX_RAW_SESSIONS=1 TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" --pick-project 2>&1)"; then
    fail "expected a shifted dashboard marker to be rejected"
  fi

  assert_string_contains "$output" "tmux returned invalid session metadata"
  assert_no_tmux_work_window "$log"
}

test_project_picker_batches_tmux_session_metadata() {
  local xdg empty_search first_path second_path elsewhere fake_bin
  local sessions log fzf_log metadata_call metadata_call_count

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  first_path="$TEST_TMPDIR/first"
  second_path="$TEST_TMPDIR/second"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$first_path" \
    "$second_path" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$7\tfirst\t'"$first_path"$'\n$8\tsecond\t'"$second_path"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_CANCEL=1 TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" --pick-project

  assert_file_contains "$fzf_log" '* first'
  assert_file_contains "$fzf_log" '* second'
  metadata_call=$'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}\t#{@taw_agent_dashboard_session}\t#{W:#{P:#{@taw_agent}=#{@taw_agent_state};#{@taw_agent}=#{@taw_question};}}__taw_picker_end__'
  metadata_call_count="$(grep -Fxc -- "$metadata_call" "$log" || true)"
  assert_eq "1" "$metadata_call_count" "expected one batched tmux metadata query"
  assert_file_not_contains "$log" $'display-message\t-p\t-t\t'
}

test_project_picker_hides_owned_dashboard_sessions_only() {
  local xdg empty_search elsewhere fake_bin log fzf_log sessions

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" \
    >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$7\ttaw-agent-view-ordinary\t/tmp/ordinary\n'
  sessions+=$'$8\ttaw-agent-view-owned\t/tmp/owned\t1'
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  XDG_CONFIG_HOME="$xdg" TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_CANCEL=1 TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" --pick-project

  assert_file_contains "$fzf_log" '* taw-agent-view-ordinary'
  assert_file_not_contains "$fzf_log" '* taw-agent-view-owned'
}

test_project_picker_shows_unicode_agent_states_and_priority() {
  local xdg empty_search elsewhere fake_bin log fzf_log sessions

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$1\tplain\t/tmp/plain\n'
  sessions+=$'$2\tidle\t/tmp/idle\tcodex=idle;\n'
  sessions+=$'$3\tthinking\t/tmp/thinking\tcodex=idle;,claude=thinking;\n'
  sessions+=$'$4\tacknowledged\t/tmp/ack\tcodex=idle;,claude=acknowledged;\n'
  sessions+=$'$5\twaiting\t/tmp/waiting\tcodex=thinking;codex=waiting;'
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  XDG_CONFIG_HOME="$xdg" TAW_ICONS=unicode TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_CANCEL=1 TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" run_taw "$elsewhere" -ts

  assert_file_contains "$fzf_log" '* plain'
  assert_file_contains "$fzf_log" '○ idle'
  assert_file_contains "$fzf_log" '◐ thinking'
  assert_file_contains "$fzf_log" '… acknowledged'
  assert_file_contains "$fzf_log" '◉ waiting'
}

test_project_picker_shows_nerd_agent_states() {
  local xdg empty_search elsewhere fake_bin log fzf_log sessions

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$1\tidle\t/tmp/idle\tcodex=idle;\n'
  sessions+=$'$2\tthinking\t/tmp/thinking\tclaude=thinking;\n'
  sessions+=$'$3\tacknowledged\t/tmp/ack\tcodex=acknowledged;\n'
  sessions+=$'$4\twaiting\t/tmp/waiting\tclaude=waiting;'
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  XDG_CONFIG_HOME="$xdg" TAW_ICONS=nerd TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_CANCEL=1 TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" run_taw "$elsewhere" -ts

  assert_file_contains "$fzf_log" '󰚩 idle'
  assert_file_contains "$fzf_log" '󰔟 thinking'
  assert_file_contains "$fzf_log" '… acknowledged'
  assert_file_contains "$fzf_log" '󰹇 waiting'
}

test_project_picker_auto_detects_agent_icons() {
  local xdg empty_search elsewhere fake_bin log fzf_log sessions

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$1\tidle\t/tmp/idle\tcodex=idle;'
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  make_fake_fc_list "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-nerd.log"

  XDG_CONFIG_HOME="$xdg" TAW_ICONS=auto TAW_FAKE_FONT_HAS_NERD=1 \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_FZF_CANCEL=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" run_taw "$elsewhere" -ts
  assert_file_contains "$fzf_log" '󰚩 idle'

  fzf_log="$TEST_TMPDIR/fzf-unicode.log"
  XDG_CONFIG_HOME="$xdg" TAW_ICONS=auto TAW_FAKE_FONT_HAS_NERD=0 \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_FZF_CANCEL=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" run_taw "$elsewhere" -ts
  assert_file_contains "$fzf_log" '○ idle'
}

test_project_picker_rejects_invalid_icon_style() {
  local elsewhere fake_bin log output

  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  if output="$(TAW_ICONS=pictures TAW_FAKE_TMUX_SESSIONS= \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere" -ts 2>&1)"; then
    fail "expected invalid TAW_ICONS to fail"
  fi
  assert_string_contains "$output" 'TAW_ICONS must be auto, nerd, or unicode'
}

test_explicit_picker_prefetches_mode_snapshots() {
  local xdg projects_home target repo repo_real fake_bin no_fzf_path
  local log git_log marker picker_tmp args_log version_log metadata_call
  local branch_call
  local -a fzf_args

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  target="$projects_home/target"
  repo="$TEST_TMPDIR/repo"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$target"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  make_logging_git "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"
  git_log="$TEST_TMPDIR/git.log"
  marker="$TEST_TMPDIR/branch-prefetch-started"
  picker_tmp="$TEST_TMPDIR/picker-tmp"
  args_log="$TEST_TMPDIR/fzf-args.log"
  version_log="$TEST_TMPDIR/fzf-version.log"
  mkdir -p "$picker_tmp"
  export TAW_GIT_LOG="$git_log"
  export TAW_GIT_MARKER="$marker"

  XDG_CONFIG_HOME="$xdg" TMPDIR="$picker_tmp" EDITOR=vim TAW_FAKE_TMUX_SESSIONS= \
    TAW_FAKE_FZF_KEYS=$'tab\ntab\ntab\ntab\nnone' \
    TAW_FAKE_FZF_MATCH="$target" TAW_FAKE_FZF_WAIT_FOR_FILE="$marker" \
    TAW_FZF_ARGS_LOG="$args_log" TAW_FZF_VERSION_LOG="$version_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" run_taw "$repo" --mode=session
  unset TAW_GIT_LOG TAW_GIT_MARKER TAW_REAL_GIT

  assert_exists "$marker"
  fzf_args=()
  while IFS= read -r fzf_arg; do
    fzf_args+=( "$fzf_arg" )
  done <"$args_log"
  assert_eq "5" "${#fzf_args[@]}" "expected repeated cycling through cached modes"
  branch_call=$'-C\t'"$repo_real"$'\tfor-each-ref\t--sort=refname\t--format=%(refname)%09%(worktreepath)\trefs/heads'
  assert_eq "1" "$(grep -Fxc -- "$branch_call" "$git_log")" \
    "expected one branch snapshot"
  assert_file_not_contains "$git_log" $'worktree\tlist\t--porcelain\t-z'
  metadata_call=$'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}\t#{@taw_agent_dashboard_session}\t#{W:#{P:#{@taw_agent}=#{@taw_agent_state};#{@taw_agent}=#{@taw_question};}}__taw_picker_end__'
  assert_eq "1" "$(grep -Fxc -- "$metadata_call" "$log")" \
    "expected one session snapshot"
  assert_eq "1" "$(wc -l <"$version_log" | tr -d ' ')" \
    "expected one fzf version check"
  if compgen -G "$picker_tmp/taw-picker.*" >/dev/null; then
    fail "expected picker snapshot files to be cleaned up"
  fi
}

test_explicit_picker_starts_fzf_before_rows_finish() {
  local xdg projects_home target target_real elsewhere fake_bin no_fzf_path
  local log fzf_log started

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  target="$projects_home/target"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$target"
  target_real="$(cd "$target" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"
  started="$TEST_TMPDIR/fzf-started"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_SESSIONS= \
    TAW_FAKE_TMUX_WAIT_FOR_FILE="$started" TAW_FAKE_FZF_STARTED_FILE="$started" \
    TAW_FAKE_FZF_MATCH="$target" TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --mode=session

  assert_exists "$started"
  assert_file_contains "$fzf_log" "$target"
  assert_file_contains "$log" $'-c\t'"$target_real"$'\tvim'
}

test_explicit_picker_handles_early_fzf_exit() {
  local xdg projects_home target elsewhere fake_bin no_fzf_path
  local log cancel_log picker_tmp directory_name i rc
  local -a directories

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  target="$projects_home/000-target"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere" "$target"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  directories=()
  for ((i = 0; i < 800; i++)); do
    printf -v directory_name \
      'project-%04d-abcdefghijklmnopqrstuvwxyz-abcdefghijklmnopqrstuvwxyz-abcdefghijklmnopqrstuvwxyz' "$i"
    directories+=( "$projects_home/$directory_name" )
  done
  mkdir "${directories[@]}"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  picker_tmp="$TEST_TMPDIR/picker-tmp"
  mkdir -p "$picker_tmp"

  XDG_CONFIG_HOME="$xdg" TMPDIR="$picker_tmp" EDITOR=vim TAW_FAKE_TMUX_SESSIONS= \
    TAW_FAKE_FZF_CLOSE_EARLY=1 TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --mode=session

  assert_file_contains "$log" $'new-session\t'
  assert_file_contains "$log" "$projects_home/"

  cancel_log="$TEST_TMPDIR/tmux-cancel.log"
  set +e
  XDG_CONFIG_HOME="$xdg" TMPDIR="$picker_tmp" EDITOR=vim TAW_FAKE_TMUX_SESSIONS= \
    TAW_FAKE_FZF_CLOSE_EARLY=1 TAW_FAKE_FZF_CANCEL=1 \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$cancel_log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$elsewhere" --mode=session
  rc=$?
  set -e

  assert_eq "0" "$rc" "expected early fzf cancellation to return successfully"
  assert_no_tmux_work_window "$cancel_log"
  if compgen -G "$picker_tmp/taw-picker.*" >/dev/null; then
    fail "expected picker snapshot files to be cleaned up after fzf exits"
  fi
}

test_explicit_picker_cancels_while_active_producer_is_idle() {
  local xdg elsewhere fake_bin no_fzf_path log picker_tmp config_fifo
  local completed started runner_pid writer_pid i rc

  xdg="$TEST_TMPDIR/xdg"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$elsewhere"
  config_fifo="$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  mkfifo "$config_fifo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  picker_tmp="$TEST_TMPDIR/picker-tmp"
  completed="$TEST_TMPDIR/taw-completed"
  started="$TEST_TMPDIR/fzf-started"
  mkdir -p "$picker_tmp"

  (
    set +e
    XDG_CONFIG_HOME="$xdg" TMPDIR="$picker_tmp" EDITOR=vim \
      TAW_FAKE_FZF_CANCEL_BEFORE_READ=1 TAW_FAKE_FZF_STARTED_FILE="$started" \
      TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      TAW_RUN_PATH="$no_fzf_path" run_taw "$elsewhere" --mode=session
    rc=$?
    printf '%s\n' "$rc" >"$completed"
  ) &
  runner_pid=$!

  for ((i = 0; i < 200; i++)); do
    [[ -f "$completed" ]] && break
    sleep 0.01
  done
  if [[ ! -f "$completed" ]]; then
    printf 'TS_SEARCH_PATHS=("%s")\n' "$elsewhere" >"$config_fifo" &
    writer_pid=$!
    wait "$runner_pid" 2>/dev/null || true
    # Cancellation can remove the FIFO reader before the fallback writer opens it.
    kill "$writer_pid" 2>/dev/null || true
    wait "$writer_pid" 2>/dev/null || true
    fail "expected picker cancellation to stop an idle stream promptly"
  fi
  wait "$runner_pid"

  rc="$(<"$completed")"
  assert_eq "0" "$rc" "expected idle-stream cancellation to return successfully"
  assert_exists "$started"
  assert_no_tmux_work_window "$log"
  if compgen -G "$picker_tmp/taw-picker.*" >/dev/null; then
    fail "expected picker snapshot files to be cleaned up after fzf exits"
  fi
}

test_project_picker_skips_unsafe_current_tmux_session() {
  local xdg projects_home repo elsewhere unsafe_path fake_bin no_fzf_path
  local sessions log fzf_log

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  unsafe_path="$TEST_TMPDIR/current"$'\t'"session"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere" "$unsafe_path"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"
  sessions=$'$1\tcurrent\t'"$unsafe_path"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_TEST_TMUX=/tmp/tmux \
    TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_MATCH="$repo" \
    TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 TAW_FAKE_FZF_FAIL_ON_SECOND=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --pick-project

  assert_file_contains "$fzf_log" "$repo"
  assert_file_not_contains "$fzf_log" '* current'
  assert_file_contains "$log" \
    $'list-sessions\t-F\t#{session_id}\t#{session_name}\t#{session_path}\t#{@taw_agent_dashboard_session}\t#{W:#{P:#{@taw_agent}=#{@taw_agent_state};#{@taw_agent}=#{@taw_question};}}__taw_picker_end__\t-f\t#{!=:#{session_id},$1}'
  assert_file_not_contains "$log" $'display-message\t-p\t-t\t$1\t#{session_path}'
}

test_empty_prompt_project_picker_resolves_tmux_session_row() {
  local xdg empty_search repo repo_real elsewhere fake_bin log fzf_log sessions no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  repo="$TEST_TMPDIR/repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  sessions=$'agent\t'"$repo_real"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='ignored-agent' TAW_FAKE_TMUX_HAS_SESSION=1 \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_FZF_MATCH='* agent' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 TAW_FAKE_FZF_FAIL_ON_SECOND=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere"

  assert_file_contains "$fzf_log" '* agent'
  assert_file_contains "$log" $'attach-session\t-t\t$1'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'select-window\t'
  assert_file_not_contains "$log" $'ignored-agent'
}

test_project_picker_tmux_row_preserves_active_window_inside_tmux() {
  local xdg empty_search session_path elsewhere fake_bin log fzf_log sessions no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  session_path="$TEST_TMPDIR/session-path"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$session_path" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$9\ttarget\t'"$session_path"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_FZF_KEYS=alt-enter \
    TAW_FAKE_TMUX_CURRENT_SESSION_NAME=current TAW_FAKE_TMUX_HAS_SESSION_TARGETS='$9' \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_FZF_MATCH='* target' \
    TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" -ts -agent "claude --resume" -ed "nvim ." -sh "npm test"

  assert_file_contains "$fzf_log" '* target'
  assert_file_contains "$log" $'switch-client\t-t\t$9'
  assert_file_not_contains "$log" $'attach-session\t'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'select-window\t'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_not_contains "$log" $'claude --resume'
  assert_file_not_contains "$log" $'nvim .'
  assert_file_not_contains "$log" $'npm test'
}

test_project_picker_tmux_row_links_active_window_with_peer() {
  local xdg empty_search session_path elsewhere fake_bin log fzf_log sessions no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  session_path="$TEST_TMPDIR/session-path"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$session_path" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$9\ttarget\t'"$session_path"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_TEST_TMUX=/tmp/tmux \
    TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' TAW_FAKE_TMUX_HAS_SESSION_TARGETS='$9' \
    TAW_FAKE_TMUX_CURRENT_WINDOW_ID='@9' \
    TAW_FAKE_TMUX_CURRENT_SESSION_WINDOWS=$'@1\n@2' TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_MATCH='* target' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" -ts --peer

  assert_file_contains "$fzf_log" '* target'
  assert_file_contains "$log" $'display-message\t-p\t-t\t$9:\t#{window_id}'
  assert_file_contains "$log" $'list-windows\t-t\t$1\t-F\t#{window_id}'
  assert_file_contains "$log" $'link-window\t-d\t-s\t@9\t-t\t$1:'
  assert_file_contains "$log" $'select-window\t-t\t@9'
  assert_file_not_contains "$log" $'switch-client\t'
  assert_file_not_contains "$log" $'attach-session\t'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'new-session\t'
  assert_file_not_contains "$log" $'select-pane\t'
}

test_project_picker_tmux_row_reuses_linked_active_window_with_peer() {
  local xdg empty_search session_path elsewhere fake_bin log fzf_log sessions no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  session_path="$TEST_TMPDIR/session-path"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$session_path" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$9\ttarget\t'"$session_path"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_TEST_TMUX=/tmp/tmux \
    TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' TAW_FAKE_TMUX_HAS_SESSION_TARGETS='$9' \
    TAW_FAKE_TMUX_CURRENT_WINDOW_ID='@9' \
    TAW_FAKE_TMUX_CURRENT_SESSION_WINDOWS=$'@1\n@9' TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_MATCH='* target' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" -ts --peer

  assert_file_contains "$fzf_log" '* target'
  assert_file_contains "$log" $'select-window\t-t\t@9'
  assert_file_not_contains "$log" $'link-window\t'
  assert_file_not_contains "$log" $'switch-client\t'
  assert_file_not_contains "$log" $'attach-session\t'
}

test_project_picker_tmux_row_uses_session_identity() {
  local xdg empty_search tmux_repo tmux_real collision elsewhere fake_bin log fzf_log sessions no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  tmux_repo="$TEST_TMPDIR/session-repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  collision="$elsewhere/dupe"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$tmux_repo"
  make_git_repo "$collision"
  tmux_real="$(cd "$tmux_repo" && pwd -P)"
  sessions=$'dupe\t'"$tmux_real"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_HAS_SESSION=1 \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_FZF_MATCH='* dupe' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere"

  assert_file_contains "$fzf_log" '* dupe'
  assert_file_contains "$log" $'attach-session\t-t\t$1'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'select-window\t'
  assert_file_not_contains "$log" $'-c\t'"$collision"
}

test_project_picker_tmux_row_ignores_projects_home_collision() {
  local xdg empty_search projects_home tmux_repo tmux_real collision elsewhere fake_bin log fzf_log sessions no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  projects_home="$TEST_TMPDIR/projects"
  tmux_repo="$TEST_TMPDIR/session-repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  collision="$projects_home/dupe"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$tmux_repo"
  make_git_repo "$collision"
  tmux_real="$(cd "$tmux_repo" && pwd -P)"
  sessions=$'dupe\t'"$tmux_real"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  printf '\n' | PROJECTS_HOME="$projects_home" XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_HAS_SESSION=1 \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_FZF_MATCH='* dupe' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere"

  assert_file_contains "$fzf_log" '* dupe'
  assert_file_contains "$log" $'attach-session\t-t\t$1'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'select-window\t'
  assert_file_not_contains "$log" $'-c\t'"$collision"
}

test_project_picker_tmux_row_fails_if_session_disappears() {
  local xdg empty_search selected_repo basename_repo basename_real elsewhere fake_bin log fzf_log sessions after_sessions no_fzf_path rc

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  selected_repo="$TEST_TMPDIR/selected-repo"
  basename_repo="$TEST_TMPDIR/dupe"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$selected_repo"
  make_git_repo "$basename_repo"
  basename_real="$(cd "$basename_repo" && pwd -P)"
  sessions=$'dupe\t'"$selected_repo"
  after_sessions=$'other\t'"$basename_real"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  set +e
  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_HAS_SESSION=1 \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_SESSIONS_AFTER_FIRST="$after_sessions" \
    TAW_FAKE_FZF_MATCH='* dupe' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere"
  rc=$?
  set -e

  [[ $rc -ne 0 ]] || fail "expected disappeared tmux session to fail"
  assert_file_contains "$fzf_log" '* dupe'
  assert_no_tmux_work_window "$log"
  assert_file_not_contains "$log" $'-c\t'"$basename_real"
}

test_project_picker_tmux_row_rejects_same_name_replacement() {
  local xdg empty_search selected_repo selected_real elsewhere fake_bin log fzf_log sessions after_sessions no_fzf_path rc

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  selected_repo="$TEST_TMPDIR/selected-repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$selected_repo"
  selected_real="$(cd "$selected_repo" && pwd -P)"
  sessions=$'$1\tdupe\t'"$selected_real"
  after_sessions=$'$2\tdupe\t'"$selected_real"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  set +e
  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_HAS_SESSION=1 \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_SESSIONS_AFTER_FIRST="$after_sessions" \
    TAW_FAKE_FZF_MATCH='* dupe' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere"
  rc=$?
  set -e

  [[ $rc -ne 0 ]] || fail "expected same-name replacement tmux session to fail"
  assert_file_contains "$fzf_log" '* dupe'
  assert_no_tmux_work_window "$log"
  assert_file_not_contains "$log" $'-c\t'"$selected_real"
}

test_project_picker_tmux_row_rejects_replacement_after_revalidation() {
  local xdg empty_search selected_repo selected_real elsewhere fake_bin log fzf_log sessions no_fzf_path rc

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  selected_repo="$TEST_TMPDIR/selected-repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$selected_repo"
  selected_real="$(cd "$selected_repo" && pwd -P)"
  sessions=$'$1\tdupe\t'"$selected_real"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  set +e
  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim \
    TAW_FAKE_TMUX_HAS_SESSION_TARGETS=$'dupe\n' TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_FZF_MATCH='* dupe' TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere"
  rc=$?
  set -e

  [[ $rc -ne 0 ]] || fail "expected post-revalidation tmux session replacement to fail"
  assert_file_contains "$fzf_log" '* dupe'
  assert_file_contains "$log" $'has-session\t-t\t$1'
  assert_file_not_contains "$log" $'has-session\t-t\tdupe'
  assert_no_tmux_work_window "$log"
  assert_file_not_contains "$log" $'-c\t'"$selected_real"
}

test_empty_prompt_project_picker_cancel_returns_without_tmux_window() {
  local xdg projects_home repo elsewhere fake_bin log rc

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/repo"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  set +e
  printf '\n' | XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_CANCEL=1 \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere"
  rc=$?
  set -e

  assert_eq "0" "$rc" "expected fzf cancellation to return successfully"
  assert_no_tmux_work_window "$log"
}

test_project_picker_flag_error_fails_without_tmux_window() {
  local xdg projects_home repo current_repo fake_bin log rc

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/repo"
  current_repo="$TEST_TMPDIR/current"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"
  make_git_repo "$current_repo"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  set +e
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_STATUS=1 \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$current_repo" --pick-project
  rc=$?
  set -e

  [[ $rc -ne 0 ]] || fail "expected project picker fzf error to fail"
  assert_no_tmux_work_window "$log"
}

run_project_prompt_pty() {
  zsh -fc '
    zmodload zsh/zpty || exit 1
    worker() {
      [[ -t 0 && -t 1 ]] || exit 1
      fpath=("$TAW_FUNC_DIR" $fpath)
      autoload -U taw
      taw
      print "RESULT:${?}:end"
    }
    wait_for() {
      local chunk output
      repeat 200; do
        chunk=
        zpty -r prompt chunk
        output+=$chunk
        [[ "$output" == *"$1"* ]] && return 0
        sleep 0.025
      done
      print -ru2 -- "Expected $1, saw: $output"
      return 1
    }
    zpty -b prompt worker || exit 1
    {
      wait_for "empty opens fzf" && zpty -w -n prompt "$1" && wait_for "RESULT:0:end"
    } always {
      zpty -d prompt
    }
  ' taw "$1"
}

test_project_prompt_terminal() (
  local fake_bin project
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  export HOME="$TEST_TMPDIR/home" XDG_CONFIG_HOME="$TEST_TMPDIR/xdg"
  export TAW_FUNC_DIR="$REPO_ROOT/home/.local/share/zsh/functions"
  export PATH="$fake_bin:$PATH" TMUX="" EDITOR=vim TAW_TMUX_LOG="$TEST_TMPDIR/tmux.log"
  export TAW_FZF_INPUT_LOG="$TEST_TMPDIR/fzf.log" TAW_FAKE_FZF_CANCEL=1
  project="$HOME/projects/a path\with spaces"
  mkdir -p "$project" "$XDG_CONFIG_HOME/tmux-sessionizer"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$HOME/projects" >"$XDG_CONFIG_HOME/tmux-sessionizer/tmux-sessionizer.conf"
  cd "$HOME" || exit 1

  run_project_prompt_pty $'\e' || fail "Escape alone should cancel"
  [[ ! -f "$TAW_TMUX_LOG" && ! -f "$TAW_FZF_INPUT_LOG" ]] || fail "Escape invoked tmux or fzf"

  run_project_prompt_pty $'\r' || fail "Enter should open the picker"
  assert_file_contains "$TAW_FZF_INPUT_LOG" "$project"
  assert_no_tmux_work_window "$TAW_TMUX_LOG"

  run_project_prompt_pty "$project"$'\r' || fail "typed path failed"
  assert_file_contains "$TAW_TMUX_LOG" $'\t-c\t'"$(cd "$project" && pwd -P)"$'\tvim'
)

test_project_prompt_escape_returns_without_tmux_window() {
  local elsewhere fake_bin log rc

  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  set +e
  printf '\033\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$elsewhere"
  rc=$?
  set -e

  assert_eq "0" "$rc" "expected prompt escape to return successfully"
  [[ ! -f "$log" ]] || fail "expected tmux not to run after prompt escape"
}

test_project_picker_flag_bypasses_current_repo_detection() {
  local flag xdg projects_home current_repo picked_repo picked_real fake_bin log fzf_log no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  current_repo="$TEST_TMPDIR/current"
  picked_repo="$projects_home/picked"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$current_repo"
  make_git_repo "$picked_repo"
  picked_real="$(cd "$picked_repo" && pwd -P)"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  for flag in --pick-project --picker; do
    log="$TEST_TMPDIR/tmux$flag.log"
    fzf_log="$TEST_TMPDIR/fzf-input$flag.log"

    XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='ignored' TAW_FAKE_FZF_MATCH="$picked_repo" \
      TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 TAW_FAKE_FZF_FAIL_ON_SECOND=1 \
      TAW_FAKE_FZF_COUNT_FILE="$fzf_log.count" TAW_FZF_INPUT_LOG="$fzf_log" \
      TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$current_repo" "$flag" -agent "claude --resume" -ed "nvim ." -sh "npm test"

    assert_file_contains "$fzf_log" "$picked_repo"
    assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tpicked\t-n\t🏡 picked\t-c\t'"$picked_real"$'\tnvim .'
    assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$picked_real"$'\tclaude --resume'
    assert_file_contains "$log" $'split-window\t-v\t-P\t-F\t#{pane_id}\t-t\t%2\t-c\t'"$picked_real"$'\tnpm test'
    assert_file_contains "$log" $'select-pane\t-t\t%1'
    assert_file_not_contains "$log" $'ignored'
    assert_file_not_contains "$log" $'-s\tcurrent'
  done
}

test_project_picker_flag_cancel_returns_without_tmux_window() {
  local xdg projects_home repo current_repo fake_bin log rc

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/repo"
  current_repo="$TEST_TMPDIR/current"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"
  make_git_repo "$current_repo"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  log="$TEST_TMPDIR/tmux.log"

  set +e
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_CANCEL=1 \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$current_repo" --pick-project
  rc=$?
  set -e

  assert_eq "0" "$rc" "expected project picker flag cancellation to return successfully"
  assert_no_tmux_work_window "$log"
}

test_project_picker_flag_ignores_taw_agent_without_explicit_agent() {
  local xdg projects_home repo current_repo picked_real fake_bin log fzf_log no_fzf_path
  local rc last_tmux=none fzf_status=not-started

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$projects_home/repo"
  current_repo="$TEST_TMPDIR/current"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$current_repo"
  make_git_repo "$repo"
  picked_real="$(cd "$repo" && pwd -P)"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='ignored-agent' TAW_FAKE_FZF_MATCH="$repo" \
    TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 TAW_FAKE_FZF_FAIL_ON_SECOND=1 TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_FZF_STARTED_FILE="$TEST_TMPDIR/fzf-started" TAW_FAKE_FZF_EXIT_FILE="$TEST_TMPDIR/fzf-exit" \
    TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$current_repo" --pick-project -sh "npm test" -sh "echo later" || {
      rc=$?
      [[ ! -s "$log" ]] || last_tmux="$(tail -n 1 "$log" | cut -f1)"
      [[ ! -f "$TEST_TMPDIR/fzf-started" ]] || fzf_status=started
      [[ ! -s "$TEST_TMPDIR/fzf-exit" ]] || fzf_status="$(<"$TEST_TMPDIR/fzf-exit")"
      fail "taw exited $rc (fzf=$fzf_status, last tmux command=$last_tmux)"
    }

  assert_file_contains "$fzf_log" "$repo"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\trepo\t-n\t🏡 repo\t-c\t'"$picked_real"$'\tvim'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$picked_real"$'\tnpm test'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%2\t-c\t'"$picked_real"$'\techo later'
  assert_file_not_contains "$log" $'split-window\t-v\t'
  assert_file_not_contains "$log" $'ignored-agent'
  assert_file_contains "$log" $'select-pane\t-t\t%1'
}

test_project_picker_flag_opens_bare_wrapper_default_worktree_without_second_picker() {
  local xdg projects_home current_repo project project_real fake_bin log fzf_log no_fzf_path

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  current_repo="$TEST_TMPDIR/current"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$current_repo"
  project="$(make_bare_wrapper "$projects_home")"

  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf-input.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_MATCH="$project" \
    TAW_FAKE_FZF_MATCH_FALLBACK_OK=1 TAW_FAKE_FZF_FAIL_ON_SECOND=1 TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$current_repo" --pick-project

  assert_file_contains "$fzf_log" "$project"
  project_real="$(cd "$project/.worktrees/main" && pwd -P)"
  assert_file_contains "$log" $'new-session\t-d\t-P\t-F\t#{session_id}\t#{session_name}\t#{window_id}\t#{pane_id}\t-s\tproject\t-n\t🏡 project\t-c\t'"$project_real"$'\tvim'
  assert_file_not_contains "$log" $'split-window\t'
  assert_file_contains "$log" $'select-pane\t-t\t%1'
}

test_unresolved_project_creation_rejects_two_pending_operands_before_mkdir() {
  local fake_bin log repo_target bare_target

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  repo_target="$TEST_TMPDIR/elsewhere/repo-two"
  bare_target="$TEST_TMPDIR/elsewhere/bare-two"

  if printf 'y\nrepo\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$repo_target" feature-x develop; then
    fail "expected repo create with two operands to fail"
  fi
  assert_not_exists "$repo_target"

  rm -f "$log"
  if printf 'y\nbare\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$bare_target" feature-x develop; then
    fail "expected bare create with two operands to fail"
  fi
  assert_not_exists "$bare_target"
}

test_bare_creation_rejects_escape_and_absolute_worktree_inputs_before_mkdir() {
  local fake_bin log escape_target absolute_target

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  escape_target="$TEST_TMPDIR/elsewhere/bare-escape"
  absolute_target="$TEST_TMPDIR/elsewhere/bare-absolute"

  if printf 'y\nbare\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$escape_target" '../outside/foo'; then
    fail "expected bare create with escaping relative path to fail"
  fi
  assert_not_exists "$escape_target"

  rm -f "$log"
  if printf 'y\nbare\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$absolute_target" "$TEST_TMPDIR/absolute/foo"; then
    fail "expected bare create with absolute path to fail"
  fi
  assert_not_exists "$absolute_target"
}

test_bare_creation_pending_worktree_path_becomes_branch() {
  local fake_bin log positional_target branch_target branch worktree_real

  mkdir -p "$TEST_TMPDIR/elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  positional_target="$TEST_TMPDIR/elsewhere/bare-positional"
  branch_target="$TEST_TMPDIR/elsewhere/bare-branch"

  printf 'y\nbare\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$positional_target" fix/broken-feature
  branch="$(git -C "$positional_target/.worktrees/fix/broken-feature" branch --show-current)"
  worktree_real="$(cd "$positional_target/.worktrees/fix/broken-feature" && pwd -P)"
  assert_eq "fix/broken-feature" "$branch" "expected pending positional bare worktree path to become branch"
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'

  rm -f "$log"
  printf 'y\nbare\n' | EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$TEST_TMPDIR/elsewhere" -p "$branch_target" -b fix/broken-feature
  branch="$(git -C "$branch_target/.worktrees/fix/broken-feature" branch --show-current)"
  worktree_real="$(cd "$branch_target/.worktrees/fix/broken-feature" && pwd -P)"
  assert_eq "fix/broken-feature" "$branch" "expected pending -b bare worktree path to become branch"
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_project_picker_aliases_reject_project_branch_and_positionals() {
  local repo fake_bin alias log output incompatible
  local -a incompatible_args

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"

  for alias in -ts --ts -picker --picker -pick-project --pick-project; do
    log="$TEST_TMPDIR/tmux-${alias//[^[:alnum:]]/_}.log"

    if output="$(EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$repo" "$alias" -p "$repo" 2>&1)"; then
      fail "expected $alias with -p to fail"
    fi
    assert_string_contains "$output" \
      "picker mode cannot be combined with -p, -b, or positionals"
    [[ ! -f "$log" ]] || fail "expected tmux not to run after $alias with -p"
  done

  log="$TEST_TMPDIR/tmux-canonical.log"
  for incompatible in '-b develop' 'feature-x' 'feature-x develop'; do
    read -r -a incompatible_args <<<"$incompatible"
    if EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$repo" --picker "${incompatible_args[@]}"; then
      fail "expected --picker with $incompatible to fail"
    fi
    [[ ! -f "$log" ]] || fail "expected tmux not to run after --picker with $incompatible"
  done
}

test_explicit_picker_mode_aliases_are_accepted() {
  local repo fake_bin no_fzf_path mode log fzf_log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  mode=b
  log="$TEST_TMPDIR/tmux-$mode.log"
  fzf_log="$TEST_TMPDIR/fzf-$mode.log"
  EDITOR=vim TAW_FAKE_FZF_MATCH=develop TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode="$mode"

  assert_file_contains "$fzf_log" $'\tbranch\tdevelop\trefs/heads/develop\t'
  assert_file_contains "$log" $'-c\t'"$(cd "$repo/.worktrees/develop" && pwd -P)"$'\tvim'
}

test_session_mode_aliases_use_project_picker() {
  local xdg projects_home target target_real elsewhere fake_bin no_fzf_path mode log

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  target="$projects_home/target"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$target"
  target_real="$(cd "$target" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  mode=ts
  log="$TEST_TMPDIR/tmux-$mode.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_MATCH="$target" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --mode="$mode"
  assert_file_contains "$log" $'-c\t'"$target_real"$'\tvim'
}

test_branch_picker_marks_assigned_and_omits_current_worktree() {
  local repo repo_real linked linked_real detached fake_bin no_fzf_path log fzf_log args_log

  repo="$TEST_TMPDIR/repo"
  linked="$TEST_TMPDIR/develop-worktree"
  detached="$TEST_TMPDIR/detached-worktree"
  make_git_repo "$repo"
  git -C "$repo" worktree add "$linked" develop >/dev/null 2>&1
  git -C "$repo" worktree add --detach "$detached" HEAD >/dev/null 2>&1
  repo_real="$(cd "$repo" && pwd -P)"
  linked_real="$(cd "$linked" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"
  args_log="$TEST_TMPDIR/fzf-args.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_file_contains "$fzf_log" $'\e[36m+ develop\e[0m\tbranch\tdevelop\trefs/heads/develop\t'"$linked_real"
  assert_file_not_contains "$fzf_log" $'\tbranch\tmain\t'
  assert_file_not_contains "$fzf_log" detached-worktree
  assert_file_contains "$args_log" '--ansi'
  assert_file_not_contains "$args_log" '--gutter'
  assert_file_not_contains "$args_log" '--pointer'
  assert_file_contains "$log" $'-c\t'"$linked_real"$'\tvim'
  assert_eq main "$(git -C "$repo" branch --show-current)" \
    "expected branch mode not to switch the primary worktree"

  log="$TEST_TMPDIR/tmux-linked.log"
  fzf_log="$TEST_TMPDIR/fzf-linked.log"
  EDITOR=vim TAW_FAKE_FZF_MATCH=main TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$linked" --mode=branch
  assert_file_contains "$fzf_log" $'\e[36m+ main\e[0m\tbranch\tmain\trefs/heads/main\t'"$repo_real"
  assert_file_not_contains "$fzf_log" $'\tbranch\tdevelop\t'
  assert_file_contains "$log" $'-c\t'"$repo_real"$'\tvim'
}

test_branch_picker_skips_control_characters_in_worktree_paths() {
  local repo unsafe_worktree fake_bin no_fzf_path log fzf_log

  repo="$TEST_TMPDIR/repo"
  unsafe_worktree="$TEST_TMPDIR/unsafe"$'\t'"worktree"
  make_git_repo "$repo"
  git -C "$repo" worktree add -qb topic "$unsafe_worktree"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_file_contains "$fzf_log" $'  develop\tbranch\tdevelop\trefs/heads/develop\t'
  assert_file_not_contains "$fzf_log" unsafe
  assert_file_contains "$log" $'-c\t'"$(cd "$repo/.worktrees/develop" && pwd -P)"$'\tvim'
}

test_branch_picker_preserves_spaces_and_unicode_in_worktree_paths() {
  local repo worktree worktree_real fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  worktree="$TEST_TMPDIR/linked café"
  make_git_repo "$repo"
  git -C "$repo" worktree add -qb topic "$worktree"
  worktree_real="$(cd "$worktree" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=topic \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_branch_mode_opens_existing_worktree_without_checkout() {
  local repo repo_real linked linked_real fake_bin no_fzf_path log fzf_log sessions

  repo="$TEST_TMPDIR/repo"
  linked="$TEST_TMPDIR/develop-worktree"
  make_git_repo "$repo"
  git -C "$repo" worktree add "$linked" develop >/dev/null 2>&1
  repo_real="$(cd "$repo" && pwd -P)"
  linked_real="$(cd "$linked" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"
  sessions=$'repo\t'"$repo_real"$'\n'

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" run_taw "$repo" --mode=b

  assert_file_contains "$fzf_log" \
    $'\e[36m+ develop\e[0m\tbranch\tdevelop\trefs/heads/develop\t'"$linked_real"
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}'
  assert_file_contains "$log" $'-c\t'"$linked_real"$'\tvim'
  assert_file_not_contains "$log" $'new-session\t'
  assert_eq main "$(git -C "$repo" branch --show-current)" \
    "expected assigned branch selection not to switch the primary worktree"
}

test_branch_mode_reuses_window_for_assigned_worktree() {
  local repo repo_real linked linked_real fake_bin no_fzf_path log sessions panes

  repo="$TEST_TMPDIR/repo"
  linked="$TEST_TMPDIR/develop-worktree"
  make_git_repo "$repo"
  git -C "$repo" worktree add "$linked" develop >/dev/null 2>&1
  repo_real="$(cd "$repo" && pwd -P)"
  linked_real="$(cd "$linked" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'repo\t'"$repo_real"$'\n'
  panes=$'@8\t%8\t'"$linked_real"$'\n'

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_file_contains "$log" $'select-window\t-t\t@8'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'new-session\t'
}

test_branch_mode_ignores_workmux_sidebar() {
  local repo repo_real linked linked_real fake_bin no_fzf_path log sessions panes mode

  repo="$TEST_TMPDIR/repo"
  linked="$TEST_TMPDIR/develop-worktree"
  make_git_repo "$repo"
  git -C "$repo" worktree add "$linked" develop >/dev/null 2>&1
  repo_real="$(cd "$repo" && pwd -P)"
  linked_real="$(cd "$linked" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'repo\t'"$repo_real"$'\n'
  panes=$'@8\t%8\t'"$linked_real"$'\n'

  for mode in normal peer; do
    local sidebar_panes="$panes"
    local -a args=(--mode=branch)
    if [[ "$mode" == peer ]]; then
      args+=(--peer)
      sidebar_panes=$'$1\trepo\t'"$panes"
    fi
    : >"$log"
    EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
      TAW_FAKE_FZF_MATCH=develop TAW_FAKE_TMUX_SESSIONS="$sessions" \
      TAW_FAKE_TMUX_SIDEBAR_PANES="$sidebar_panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
      TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$repo" "${args[@]}"

    assert_file_contains "$log" '#{!=:#{@workmux_role},sidebar}'
    assert_file_not_contains "$log" $'select-window\t-t\t@8'
    assert_file_contains "$log" $'new-window\t'
    assert_file_not_contains "$log" $'new-session\t'
  done
}

test_branch_mode_creates_unassigned_normal_worktree() {
  local repo worktree worktree_real fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/develop"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  worktree_real="$(cd "$worktree" && pwd -P)"
  assert_eq develop "$(git -C "$worktree" branch --show-current)" \
    "expected branch mode to create a managed worktree"
  assert_eq main "$(git -C "$repo" branch --show-current)" \
    "expected branch mode not to switch the primary worktree"
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_branch_picker_creates_new_normal_worktree_from_default_branch() {
  local repo worktree worktree_real fake_bin no_fzf_path log default_commit

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  default_commit="$(git -C "$repo" rev-parse main)"
  worktree="$repo/.worktrees/feature/new-picker-branch"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/new-picker-branch \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"

  worktree_real="$(cd "$worktree" && pwd -P)"
  assert_eq feature/new-picker-branch "$(git -C "$worktree" branch --show-current)" \
    "expected unmatched picker query to create a branch"
  assert_eq "$default_commit" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected new branch to start from the default branch"
  assert_eq main "$(git -C "$repo" branch --show-current)" \
    "expected the primary worktree to remain unchanged"
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_branch_picker_creates_from_main_when_primary_is_on_feature() {
  local repo worktree worktree_real fake_bin no_fzf_path log default_commit

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" checkout -qb feature/current
  git -C "$repo" commit -q --allow-empty -m 'feature commit'
  default_commit="$(git -C "$repo" rev-parse main)"
  [[ "$default_commit" != "$(git -C "$repo" rev-parse feature/current)" ]] \
    || fail "expected feature/current to differ from main"
  worktree="$repo/.worktrees/feature/from-main"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/from-main \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"

  worktree_real="$(cd "$worktree" && pwd -P)"
  assert_eq "$default_commit" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected an unmatched query to use main instead of the current branch"
}

test_branch_picker_creates_with_no_alternate_rows() {
  local repo worktree worktree_real fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" branch -D develop >/dev/null
  worktree="$repo/.worktrees/feature/first-picker-branch"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/first-picker-branch \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"

  worktree_real="$(cd "$worktree" && pwd -P)"
  assert_eq feature/first-picker-branch "$(git -C "$worktree" branch --show-current)" \
    "expected an unmatched query to work with no alternate branch rows"
}

test_branch_picker_creates_first_branch_in_unborn_repo() {
  local repo worktree fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/unborn"
  worktree="$repo/.worktrees/feature/first-branch"
  mkdir -p "$repo"
  git -C "$repo" init -q -b main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/first-branch \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"

  assert_eq feature/first-branch "$(git -C "$worktree" branch --show-current)" \
    "expected an unmatched query to create the first branch in an unborn repo"
  assert_file_contains "$log" $'-c\t'"$(cd "$worktree" && pwd -P)"$'\tvim'
}

test_explicit_branch_picker_rechecks_query_against_remote_refs() {
  local repo worktree fake_bin no_fzf_path log upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/delayed refs/heads/develop
  worktree="$repo/.worktrees/feature/delayed"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/delayed \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  upstream_ref="$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq origin/feature/delayed "$upstream_ref" \
    "expected a delayed remote row to remain a tracking worktree"
}

test_automatic_branch_picker_rechecks_qualified_remote_queries() {
  local repo worktree fake_bin no_fzf_path log upstream_ref

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/qualified refs/heads/develop
  worktree="$repo/.worktrees/feature/qualified"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=origin/feature/qualified \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"

  upstream_ref="$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq origin/feature/qualified "$upstream_ref" \
    "expected a qualified remote query to select the tracking worktree"
}

test_explicit_branch_picker_rejects_missing_configured_remote_query() {
  local repo fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=origin/missing \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch; then
    fail "expected an explicit picker query with a missing remote ref to fail"
  fi

  if git -C "$repo" show-ref --verify --quiet refs/heads/origin/missing; then
    fail "expected explicit picker not to create a local branch shadowing a remote"
  fi
  assert_no_tmux_work_window "$log"
}

test_automatic_branch_picker_rejects_missing_configured_remote_query() {
  local repo fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=origin/missing \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"; then
    fail "expected an automatic picker query with a missing remote ref to fail"
  fi

  if git -C "$repo" show-ref --verify --quiet refs/heads/origin/missing; then
    fail "expected automatic picker not to create a local branch shadowing a remote"
  fi
  assert_no_tmux_work_window "$log"
}

test_branch_picker_rejects_checkout_shorthand_query() {
  local repo fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" checkout -q --detach
  git -C "$repo" checkout -q main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY='@{-1}' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"; then
    fail "expected checkout shorthand to be rejected as a picker branch"
  fi

  assert_not_exists "$repo/.worktrees/@{-1}"
  assert_no_tmux_work_window "$log"
}

test_explicit_branch_picker_rejects_fully_qualified_remote_query() {
  local repo fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=refs/remotes/origin/topic \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch; then
    fail "expected a fully qualified remote query to fail"
  fi

  assert_not_exists "$repo/.worktrees/refs/remotes/origin/topic"
  if git -C "$repo" show-ref --verify --quiet refs/heads/refs/remotes/origin/topic; then
    fail "expected no local branch for a fully qualified remote query"
  fi
  assert_no_tmux_work_window "$log"
}

test_automatic_branch_picker_rejects_fully_qualified_remote_query() {
  local repo fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=refs/remotes/origin/topic \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"; then
    fail "expected a fully qualified remote query to fail"
  fi

  assert_not_exists "$repo/.worktrees/refs/remotes/origin/topic"
  if git -C "$repo" show-ref --verify --quiet refs/heads/refs/remotes/origin/topic; then
    fail "expected no local branch for a fully qualified remote query"
  fi
  assert_no_tmux_work_window "$log"
}

test_legacy_empty_branch_picker_falls_back_to_primary_worktree() {
  local repo repo_real fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" branch -D develop >/dev/null
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_VERSION=0.52.1 TAW_FAKE_FZF_NO_MATCH_QUERY=feature/legacy \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"

  assert_file_contains "$log" $'-c\t'"$repo_real"$'\tvim'
  assert_not_exists "$repo/.worktrees/feature/legacy"
}

test_explicit_branch_picker_creates_new_bare_worktree_from_default_branch() {
  local project worktree worktree_real fake_bin no_fzf_path log default_commit

  project="$(make_bare_wrapper "$TEST_TMPDIR/bare")"
  default_commit="$(git --git-dir "$project/.git" rev-parse main)"
  worktree="$project/.worktrees/feature/new-picker-branch"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/new-picker-branch \
    TAW_FAKE_TMUX_SESSIONS= TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$project" --mode=branch

  worktree_real="$(cd "$worktree" && pwd -P)"
  assert_eq feature/new-picker-branch "$(git -C "$worktree" branch --show-current)" \
    "expected explicit branch mode to create a branch from the query"
  assert_eq "$default_commit" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected bare picker branch to start from the default branch"
  assert_file_contains "$log" $'-c\t'"$worktree_real"$'\tvim'
}

test_picker_creation_honors_local_auto_setup_merge() {
  local repo="$TEST_TMPDIR/repo" fake_bin no_fzf_path
  make_git_repo "$repo"
  git -C "$repo" config branch.autoSetupMerge always
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/from-main \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$TEST_TMPDIR/tmux.log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_eq "refs/heads/main" \
    "$(git -C "$repo" for-each-ref --format='%(upstream)' refs/heads/feature/from-main)" \
    "expected branch.autoSetupMerge=always to track the local default"
}

check_picker_creation_from_remote_default() {
  local collision_tag="${1:-}"
  local project worktree default_commit fake_bin no_fzf_path log upstream

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  default_commit="$(git --git-dir "$project/.git" rev-parse main)"
  git --git-dir "$project/.git" update-ref refs/remotes/origin/main refs/heads/main
  git --git-dir "$project/.git" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  git --git-dir "$project/.git" symbolic-ref HEAD refs/heads/missing
  git --git-dir "$project/.git" update-ref -d refs/heads/main
  if [[ -n "$collision_tag" ]]; then
    git --git-dir "$project/.git" tag "$collision_tag" refs/heads/develop
  fi
  worktree="$project/.worktrees/feature/from-remote-default"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/from-remote-default \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$project" --mode=branch

  assert_eq "$default_commit" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected picker creation to use the remote default commit"
  upstream="$(git -C "$worktree" config --get branch.feature/from-remote-default.remote || true)"
  assert_eq "" "$upstream" "expected picker creation not to track the default remote"
}

test_picker_creation_from_remote_default_does_not_track_default() {
  check_picker_creation_from_remote_default
}

test_picker_creation_from_remote_default_wins_over_tag() {
  check_picker_creation_from_remote_default origin/main
}

check_bare_picker_detached_head_default() {
  local source_branch="$1" collision_tag="${2:-}"
  local project temp_worktree trunk_commit worktree default_commit fake_bin no_fzf_path log

  project="$(make_bare_wrapper "$TEST_TMPDIR")"
  temp_worktree="$TEST_TMPDIR/trunk-source"
  git --git-dir "$project/.git" worktree add -q -b "$source_branch" "$temp_worktree" main
  git -C "$temp_worktree" config user.name Test
  git -C "$temp_worktree" config user.email test@example.com
  printf 'trunk\n' >"$temp_worktree/TRUNK"
  git -C "$temp_worktree" add TRUNK
  git -C "$temp_worktree" commit -qm 'trunk commit'
  git --git-dir "$project/.git" worktree remove -f "$temp_worktree"
  trunk_commit="$(git --git-dir "$project/.git" rev-parse "refs/heads/$source_branch")"
  default_commit="$(git --git-dir "$project/.git" rev-parse refs/heads/main)"
  [[ "$trunk_commit" != "$default_commit" ]] || fail "expected trunk to differ from main"
  if [[ -n "$collision_tag" ]]; then
    git --git-dir "$project/.git" tag "$collision_tag" "$default_commit"
  fi
  git --git-dir "$project/.git" update-ref --no-deref HEAD "$trunk_commit"
  worktree="$project/.worktrees/feature/from-detached-head"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY=feature/from-detached-head \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$project" --mode=branch

  assert_eq "$trunk_commit" "$(git -C "$worktree" rev-parse HEAD)" \
    "expected picker creation to use the detached HEAD branch history"
}

test_bare_picker_preserves_detached_head_branch_default() {
  check_bare_picker_detached_head_default trunk
}

test_bare_picker_detached_head_branch_wins_over_tag() {
  check_bare_picker_detached_head_default trunk trunk
}

test_bare_picker_detached_head_keeps_heads_prefixed_branch() {
  check_bare_picker_detached_head_default heads/trunk
}

test_branch_picker_rejects_invalid_new_branch_before_mutation() {
  local repo fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  if EDITOR=vim TAW_FAKE_FZF_NO_MATCH_QUERY='bad..branch' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo"; then
    fail "expected an invalid unmatched branch query to fail"
  fi

  assert_not_exists "$repo/.worktrees/bad..branch"
  assert_no_tmux_work_window "$log"
}

test_branch_mode_creates_worktree_with_dirty_primary_checkout() {
  local repo worktree fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/develop"
  make_git_repo "$repo"
  git -C "$repo" checkout -q develop
  printf 'develop branch\n' >"$repo/README.md"
  git -C "$repo" add README.md
  git -C "$repo" commit -qm "change shared file"
  git -C "$repo" checkout -q main
  printf 'dirty primary\n' >"$repo/README.md"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_eq main "$(git -C "$repo" branch --show-current)" \
    "expected the dirty primary worktree to remain on its branch"
  assert_eq "dirty primary" "$(cat "$repo/README.md")" \
    "expected the dirty primary worktree to remain unchanged"
  assert_eq develop "$(git -C "$worktree" branch --show-current)" \
    "expected the selected branch to open in a managed worktree"
  assert_eq "develop branch" "$(cat "$worktree/README.md")" \
    "expected the managed worktree to use the selected branch"
}

test_branch_mode_creates_tracking_worktree_for_remote_branch() {
  local repo worktree fake_bin no_fzf_path log upstream_ref

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/feature/remote"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/origin.git"
  git -C "$repo" update-ref refs/remotes/origin/feature/remote refs/heads/develop
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=$'feature/remote\tbranch' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  upstream_ref="$(git -C "$worktree" rev-parse --abbrev-ref --symbolic-full-name @{u})"
  assert_eq feature/remote "$(git -C "$worktree" branch --show-current)" \
    "expected a local branch in the managed worktree"
  assert_eq origin/feature/remote "$upstream_ref" \
    "expected the managed worktree branch to track its selected remote"
  assert_eq main "$(git -C "$repo" branch --show-current)" \
    "expected the primary worktree branch to remain unchanged"
}

test_branch_mode_creates_unassigned_bare_worktree() {
  local project worktree fake_bin no_fzf_path log

  project="$(make_bare_wrapper "$TEST_TMPDIR/bare")"
  worktree="$project/.worktrees/develop"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$project" --mode=branch

  assert_eq develop "$(git -C "$worktree" branch --show-current)" \
    "expected branch mode to create the selected bare worktree"
  assert_file_contains "$log" $'-c\t'"$(cd "$worktree" && pwd -P)"$'\tvim'
}

exercise_picker_worktree_removal() {
  local kind="$1" mode="$2" version="$3"
  local repo worktree fake_bin no_fzf_path log args_log rows_log picker_tmp
  local -a picker_args=()

  if [[ "$kind" = bare ]]; then
    repo="$(make_bare_wrapper "$TEST_TMPDIR/bare")"
    git --git-dir "$repo/.git" worktree add -q "$repo/.worktrees/develop" develop
  else
    repo="$TEST_TMPDIR/repo"
    make_git_repo "$repo"
    git -C "$repo" worktree add -q "$repo/.worktrees/develop" develop
  fi
  worktree="$repo/.worktrees/develop"
  if [[ "$kind" = unicode ]]; then
    git -C "$repo" worktree move "$worktree" "$TEST_TMPDIR/worktree café space"
    worktree="$TEST_TMPDIR/worktree café space"
  fi
  [[ "$mode" != explicit ]] || picker_args=(--mode=branch)
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  if [[ "${4:-}" = hold-publication ]]; then
    hold_branch_publication "$fake_bin"
  fi
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"
  rows_log="$TEST_TMPDIR/fzf-rows.log"
  picker_tmp="$TEST_TMPDIR/picker-tmp"
  mkdir -p "$picker_tmp"

  TMPDIR="$picker_tmp" EDITOR=vim TAW_FAKE_FZF_VERSION="$version" \
    TAW_FAKE_FZF_CLOSE_EARLY="${TAW_FAKE_FZF_CLOSE_EARLY:-0}" \
    TAW_FAKE_FZF_KEYS=$'ctrl-d\ncancel' TAW_FAKE_FZF_OUTPUT_QUERIES=develop \
    TAW_FAKE_FZF_MATCH=develop TAW_FZF_ARGS_LOG="$args_log" TAW_FZF_INPUT_LOG="$rows_log" \
    TAW_FAKE_TMUX_ALL_PANES=$'%7\t'"$(cd "$repo" && pwd -P)" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" ${picker_args[@]+"${picker_args[@]}"}

  assert_not_exists "$worktree"
  if [[ "$kind" = bare ]]; then
    git --git-dir "$repo/.git" show-ref --verify --quiet refs/heads/develop
  else
    git -C "$repo" show-ref --verify --quiet refs/heads/develop
  fi
  assert_file_contains "$args_log" 'Removed worktree:'
  assert_file_not_contains "$args_log" $'--query=develop\t'
  assert_file_contains "$rows_log" $'  develop\tbranch\tdevelop\trefs/heads/develop\t'
  assert_no_tmux_work_window "$log"
  assert_file_not_contains "$log" 'kill-window'
  assert_file_not_contains "$log" 'kill-pane'
  assert_eq '' "$(find "$picker_tmp" -mindepth 1 -print)" "picker cache should be cleaned"
  if [[ "$version" = 0.52.1 ]]; then
    assert_file_contains "$args_log" '--expect='
    assert_file_contains "$args_log" 'ctrl-d'
    assert_file_not_contains "$args_log" 'ctrl-d:transform:'
  else
    assert_file_contains "$args_log" 'ctrl-d:transform:'
  fi
}

test_picker_worktree_removal_explicit_clears_query() {
  exercise_picker_worktree_removal normal explicit 0.74.2
}

test_picker_worktree_removal_automatic_unicode() {
  exercise_picker_worktree_removal unicode automatic 0.74.2
}

test_picker_worktree_removal_bare() {
  exercise_picker_worktree_removal bare explicit 0.74.2
}

test_picker_worktree_removal_legacy() {
  exercise_picker_worktree_removal normal automatic 0.52.1
}

test_picker_worktree_removal_legacy_explicit() {
  exercise_picker_worktree_removal normal explicit 0.52.1
}

hold_branch_publication() {
  local bin="$1"
  export TAW_REAL_MV
  TAW_REAL_MV="$(command -v mv)"
  # Release each fzf invocation only when the matching branch rename is in flight.
  export TAW_FAKE_FZF_WAIT_FOR_FILE="$TEST_TMPDIR/publishing"
  rm "$bin/mv"
  cat >"$bin/mv" <<'EOF'
#!/usr/bin/env bash
target="${!#}"
[[ "$target" == */branch.status ]] || exec "$TAW_REAL_MV" "$@"

trap 'rm -f "$TAW_FAKE_FZF_WAIT_FOR_FILE"; echo stopped >>"$TEST_TMPDIR/events"; exit 0' TERM
echo started >>"$TEST_TMPDIR/events"
: >"$TAW_FAKE_FZF_WAIT_FOR_FILE"
for ((i = 0; i < 200; i++)); do
  [[ -d "${target%/*}" ]] || break
  sleep 0.01
done
exit 1
EOF
  chmod +x "$bin/mv"
}

test_picker_worktree_removal_early_accept() {
  TAW_FAKE_FZF_CLOSE_EARLY=1 exercise_picker_worktree_removal normal explicit 0.74.2
}

test_picker_stops_pending_publications() {
  TAW_FAKE_FZF_CLOSE_EARLY=1 exercise_picker_worktree_removal normal explicit 0.74.2 hold-publication
  assert_eq $'started\nstopped\nstarted\nstopped' "$(cat "$TEST_TMPDIR/events")" \
    "expected refresh and cancellation to stop each pending branch publication"
}

test_picker_worktree_removal_transform_is_inert() {
  local repo fake_bin no_fzf_path log args_log bind transform output expanded kind path
  # Bash 3.2 keeps backslashes from a quoted replacement, so substitute quotes through variables.
  local empty="''" branch="'branch'"
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"
  EDITOR=vim TAW_FAKE_FZF_KEYS=cancel TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch
  bind="$(tr '\t' '\n' <"$args_log" | grep '^--bind=ctrl-d:transform:' | head -n 1)"
  transform="${bind#--bind=ctrl-d:transform:}"
  for kind in "''" "'message'" "'branch-message'" "'branch'"; do
    expanded="${transform//\{2\}/$kind}"
    expanded="${expanded//\{5\}/$empty}"
    output="$(zsh -f -c "$expanded" || true)"
    assert_eq '' "$output" "Ctrl-D should ignore missing worktree paths"
  done
  expanded="${transform//\{2\}/$branch}"
  path="'/tmp/worktree space'"
  expanded="${expanded//\{5\}/$path}"
  output="$(zsh -f -c "$expanded")"
  assert_eq 'print(ctrl-d)+accept' "$output"
}

exercise_picker_worktree_removal_refusal() {
  local scenario="$1" repo worktree invoke_dir fake_bin no_fzf_path log args_log
  local panes selection= hook= expected='Removal refused:'

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/develop"
  make_git_repo "$repo"
  git -C "$repo" worktree add -q "$worktree" develop
  invoke_dir="$repo"
  panes=$'%7\t'"$(cd "$repo" && pwd -P)"
  case "$scenario" in
    dirty) printf 'changed\n' >>"$worktree/README.md"; expected='Removal failed:' ;;
    untracked) printf 'keep\n' >"$worktree/untracked.txt"; expected='Removal failed:' ;;
    locked) git -C "$repo" worktree lock "$worktree"; expected='Removal failed:' ;;
    pane) panes=$'%8\t'"$(cd "$worktree" && pwd -P)" ;;
    descendant)
      mkdir -p "$worktree/nested"
      panes=$'%8\t'"$(cd "$worktree/nested" && pwd -P)"
      ;;
    inspection) panes= ;;
    malformed) panes=$'%8\t/path\textra' ;;
    primary)
      invoke_dir="$worktree"
      panes=$'%7\t'"$TEST_TMPDIR"
      selection=$'main\tbranch\tmain\trefs/heads/main\t'"$(cd "$repo" && pwd -P)"
      expected='Removal failed:'
      ;;
    invoking)
      invoke_dir="$worktree"
      selection=$'develop\tbranch\tdevelop\trefs/heads/develop\t'"$(cd "$worktree" && pwd -P)"
      ;;
    stale)
      hook="$TEST_TMPDIR/change-assignment.sh"
      printf 'git -C "%s" checkout -qb reassigned\n' "$worktree" >"$hook"
      ;;
  esac
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"

  EDITOR=vim TAW_FAKE_FZF_KEYS=$'ctrl-d\ncancel' TAW_FAKE_FZF_OUTPUT_QUERIES=keep-query \
    TAW_FAKE_FZF_MATCH=develop TAW_FAKE_FZF_SELECTION="$selection" \
    TAW_FAKE_FZF_AFTER_READ_SCRIPT="$hook" TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_ALL_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" run_taw "$invoke_dir" --mode=branch

  assert_exists "$worktree/README.md"
  assert_exists "$repo/README.md"
  assert_file_contains "$args_log" "$expected"
  assert_file_contains "$args_log" $'--query=keep-query\t'
  assert_no_tmux_work_window "$log"
  case "$scenario" in
    dirty) assert_file_contains "$worktree/README.md" changed ;;
    untracked) assert_file_contains "$worktree/untracked.txt" keep ;;
    locked) git -C "$repo" worktree list --porcelain | grep -q '^locked' ;;
    stale) assert_eq reassigned "$(git -C "$worktree" branch --show-current)" ;;
  esac
}

test_picker_worktree_removal_refuses_dirty() {
  exercise_picker_worktree_removal_refusal dirty
}
test_picker_worktree_removal_refuses_untracked() {
  exercise_picker_worktree_removal_refusal untracked
}
test_picker_worktree_removal_refuses_locked() {
  exercise_picker_worktree_removal_refusal locked
}
test_picker_worktree_removal_refuses_pane() {
  exercise_picker_worktree_removal_refusal pane
}
test_picker_worktree_removal_refuses_descendant() {
  exercise_picker_worktree_removal_refusal descendant
}
test_picker_worktree_removal_refuses_inspection_failure() {
  exercise_picker_worktree_removal_refusal inspection
}
test_picker_worktree_removal_refuses_malformed_panes() {
  exercise_picker_worktree_removal_refusal malformed
}
test_picker_worktree_removal_refuses_primary() {
  exercise_picker_worktree_removal_refusal primary
}
test_picker_worktree_removal_refuses_invoking() {
  exercise_picker_worktree_removal_refusal invoking
}
test_picker_worktree_removal_refuses_stale() {
  exercise_picker_worktree_removal_refusal stale
}

test_picker_worktree_removal_allows_sibling_path() {
  local repo worktree sibling fake_bin no_fzf_path log
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  worktree="$repo/.worktrees/develop"
  sibling="$worktree-other"
  git -C "$repo" worktree add -q "$worktree" develop
  mkdir -p "$sibling"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  EDITOR=vim TAW_FAKE_FZF_KEYS=$'ctrl-d\ncancel' TAW_FAKE_FZF_MATCH=develop \
    TAW_FAKE_TMUX_ALL_PANES=$'%7\t'"$(cd "$sibling" && pwd -P)" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch
  assert_not_exists "$worktree"
  assert_exists "$sibling"
  assert_no_tmux_work_window "$log"
}

exercise_legacy_removal_without_selection() {
  local mode="$1" repo fake_bin no_fzf_path log args_log count_file
  local -a picker_args=()
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  [[ "$mode" != explicit ]] || picker_args=(--mode=branch)
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"
  count_file="$TEST_TMPDIR/fzf-count"
  : >"$log"
  EDITOR=vim TAW_FAKE_FZF_VERSION=0.52.1 TAW_FAKE_FZF_KEYS=$'ctrl-d\ncancel' \
    TAW_FAKE_FZF_NO_MATCH_QUERY=no-matching-branch TAW_FAKE_FZF_COUNT_FILE="$count_file" \
    TAW_FZF_ARGS_LOG="$args_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" run_taw "$repo" ${picker_args[@]+"${picker_args[@]}"}
  assert_eq 3 "$(cat "$count_file")" "expected the picker to reopen before cancellation"
  assert_file_contains "$args_log" $'--query=no-matching-branch\t'
  assert_file_not_contains "$log" $'list-panes\t'
  assert_no_tmux_work_window "$log"
  git -C "$repo" show-ref --verify --quiet refs/heads/develop
}

test_legacy_removal_without_selection_explicit() {
  exercise_legacy_removal_without_selection explicit
}

test_legacy_removal_without_selection_automatic() {
  exercise_legacy_removal_without_selection automatic
}

test_picker_worktree_removal_unassigned_is_inert() {
  local repo fake_bin no_fzf_path log args_log
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"
  : >"$log"
  EDITOR=vim TAW_FAKE_FZF_VERSION=0.52.1 TAW_FAKE_FZF_KEYS=$'ctrl-d\ncancel' \
    TAW_FAKE_FZF_MATCH=develop TAW_FZF_ARGS_LOG="$args_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" run_taw "$repo" --mode=branch
  git -C "$repo" show-ref --verify --quiet refs/heads/develop
  assert_file_not_contains "$log" $'list-panes\t'
  assert_file_not_contains "$args_log" 'Removed worktree:'
  assert_no_tmux_work_window "$log"
}

test_picker_worktree_removal_remote_and_message_are_inert() {
  local repo fake_bin no_fzf_path log args_log target
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  git -C "$repo" remote add origin "$TEST_TMPDIR/upstream.git"
  git -C "$repo" update-ref refs/remotes/origin/remote-only refs/heads/main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  for target in remote-only message; do
    log="$TEST_TMPDIR/tmux-$target.log"
    args_log="$TEST_TMPDIR/fzf-$target.log"
    : >"$log"
    if [[ "$target" = message ]]; then
      git -C "$repo" branch -D develop >/dev/null
      git -C "$repo" update-ref -d refs/remotes/origin/remote-only
    fi
    EDITOR=vim TAW_FAKE_FZF_VERSION=0.52.1 TAW_FAKE_FZF_KEYS=$'ctrl-d\ncancel' \
      TAW_FAKE_FZF_MATCH="$target" TAW_FZF_ARGS_LOG="$args_log" \
      TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$repo" --mode=branch
    assert_file_not_contains "$log" $'list-panes\t'
    assert_file_not_contains "$args_log" 'Removed worktree:'
    assert_no_tmux_work_window "$log"
  done
}

test_picker_worktree_removal_session_has_no_shortcut() {
  local repo fake_bin no_fzf_path log args_log
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"
  EDITOR=vim TAW_FAKE_FZF_KEYS=cancel TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=session
  assert_file_not_contains "$args_log" 'ctrl-d'
  assert_file_not_contains "$args_log" 'C-D:'
  assert_no_tmux_work_window "$log"
}

test_picker_selects_fzf_bindings_by_version() {
  local repo fake_bin no_fzf_path version version_name log args_log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  version=0.53.0
  version_name="${version//[^[:alnum:]]/_}"
  log="$TEST_TMPDIR/tmux-modern-$version_name.log"
  args_log="$TEST_TMPDIR/fzf-modern-$version_name.log"
  EDITOR=vim TAW_FAKE_FZF_VERSION="$version" \
    TAW_FAKE_FZF_MATCH=develop TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_file_contains "$args_log" 'tab:print(tab)+accept'
  assert_file_contains "$args_log" 'enter:transform:'
  assert_file_contains "$args_log" 'print()+accept'
  assert_file_contains "$args_log" 'if [[ -n {2} && {2} != message && {2} != branch-message ]]'
  assert_file_not_contains "$args_log" 'if [[ -n "{2}"'
  assert_file_not_contains "$args_log" '--expect='

  for version in 0.52.1 unknown; do
    version_name="${version//[^[:alnum:]]/_}"
    log="$TEST_TMPDIR/tmux-legacy-$version_name.log"
    args_log="$TEST_TMPDIR/fzf-legacy-$version_name.log"
    EDITOR=vim TAW_FAKE_FZF_VERSION="$version" \
      TAW_FAKE_FZF_MATCH=develop TAW_FZF_ARGS_LOG="$args_log" \
      TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$repo" --mode=branch

    assert_file_contains "$args_log" \
      '--expect=tab,ctrl-s,ctrl-a,alt-z,alt-a,alt-enter'
    assert_file_not_contains "$args_log" ':transform:'
    assert_file_not_contains "$args_log" 'print('
  done

  log="$TEST_TMPDIR/tmux-version-failure.log"
  args_log="$TEST_TMPDIR/fzf-version-failure.log"
  EDITOR=vim TAW_FAKE_FZF_VERSION_STATUS=1 \
    TAW_FAKE_FZF_MATCH=develop TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch
  assert_file_contains "$args_log" \
    '--expect=tab,ctrl-s,ctrl-a,alt-z,alt-a,alt-enter'
  assert_file_not_contains "$args_log" ':transform:'
}

test_picker_enter_transform_parses_empty_fzf_placeholder() {
  local repo fake_bin no_fzf_path log args_log bind transform empty_placeholder expanded output

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"

  EDITOR=vim TAW_FAKE_FZF_MATCH=develop TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  bind="$(tr '\t' '\n' <"$args_log" | grep '^--bind=enter:transform:' | head -n 1)"
  transform="${bind#--bind=enter:transform:}"
  assert_file_contains "$args_log" 'query={q};'
  empty_placeholder="''"
  expanded="${transform//\{2\}/$empty_placeholder}"
  expanded="${expanded//\{q\}/\'feature\/new\'}"
  output="$(FZF_MATCH_COUNT=0 FZF_QUERY=feature/new zsh -f -c "$expanded")"
  assert_eq 'print(create)+accept' "$output" \
    "expected an empty fzf placeholder to reach the create action"
}

test_legacy_picker_reports_producer_failure_before_fzf() {
  local xdg empty_search session_path elsewhere fake_bin no_fzf_path
  local sessions log args_log picker_tmp output

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  session_path="$TEST_TMPDIR/session-path"
  elsewhere="$TEST_TMPDIR/elsewhere"
  picker_tmp="$TEST_TMPDIR/picker-tmp"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$session_path" \
    "$elsewhere" "$picker_tmp"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  sessions=$'$7\tunsafe\tname\t'"$session_path"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"

  if output="$(XDG_CONFIG_HOME="$xdg" TMPDIR="$picker_tmp" EDITOR=vim \
    TAW_FAKE_FZF_VERSION=0.52.1 TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FZF_ARGS_LOG="$args_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --mode=session 2>&1)"; then
    fail "expected a legacy picker producer failure to fail"
  fi

  assert_string_contains "$output" "tmux returned invalid session metadata"
  assert_not_exists "$args_log"
  assert_no_tmux_work_window "$log"
  if compgen -G "$picker_tmp/taw-picker.*" >/dev/null; then
    fail "expected legacy picker snapshot files to be cleaned up after failure"
  fi
}

test_picker_accept_keys_select_layouts() {
  local xdg projects_home target target_real elsewhere fake_bin no_fzf_path log args_log

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  target="$projects_home/target"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$target"
  target_real="$(cd "$target" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  log="$TEST_TMPDIR/tmux-shell.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='env-agent' TAW_FAKE_FZF_KEYS=ctrl-s \
    TAW_FAKE_FZF_MATCH="$target" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$elsewhere" -ts
  assert_file_contains "$log" $'-s\ttarget\t-n\t🏡 target\t-c\t'"$target_real"
  assert_file_not_contains "$log" $'split-window\t'
  assert_file_not_contains "$log" $'\tvim'
  assert_file_not_contains "$log" $'env-agent'
  assert_file_contains "$log" $'select-pane\t-t\t%1'

  log="$TEST_TMPDIR/tmux-agent.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='  env-agent  ' TAW_FAKE_FZF_KEYS=ctrl-a \
    TAW_FAKE_FZF_MATCH="$target" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$elsewhere" -ts
  assert_file_contains "$log" $'-s\ttarget\t-n\t🏡 target\t-c\t'"$target_real"$'\tenv-agent'
  assert_file_not_contains "$log" $'split-window\t'
  assert_file_not_contains "$log" $'\tvim'
  assert_file_contains "$log" $'select-pane\t-t\t%1'

  log="$TEST_TMPDIR/tmux-default-agent.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT=' ' TAW_FAKE_FZF_KEYS=ctrl-a \
    TAW_FAKE_FZF_MATCH="$target" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$elsewhere" -ts
  assert_file_contains "$log" $'-s\ttarget\t-n\t🏡 target\t-c\t'"$target_real"$'\t~/.local/bin/codex-tmux'
  assert_file_not_contains "$log" $'split-window\t'

  log="$TEST_TMPDIR/tmux-editor-shell.log"
  args_log="$TEST_TMPDIR/fzf-args.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='env-agent' TAW_FAKE_FZF_KEYS=alt-z \
    TAW_FAKE_FZF_MATCH="$target" TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" -ts -sh "npm test" -sh "echo later"
  assert_file_contains "$args_log" 'tab:print(tab)+accept'
  assert_file_not_contains "$args_log" '--expect='
  assert_file_contains "$args_log" 'ctrl-s:transform:[[ -n {2} && {2} != message ]]'
  assert_file_contains "$args_log" 'print(ctrl-s)+accept'
  assert_file_contains "$args_log" 'Opt-Z: editor+shell'
  assert_file_not_contains "$args_log" 'Opt-S:'
  assert_file_contains "$log" $'-s\ttarget\t-n\t🏡 target\t-c\t'"$target_real"$'\tvim'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$target_real"$'\tnpm test'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%2\t-c\t'"$target_real"$'\techo later'
  assert_file_not_contains "$log" $'env-agent'
  assert_file_not_contains "$log" $'split-window\t-v\t'
  assert_file_contains "$log" $'select-pane\t-t\t%1'

  log="$TEST_TMPDIR/tmux-editor-agent.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='env-agent' TAW_FAKE_FZF_KEYS=alt-a \
    TAW_FAKE_FZF_MATCH="$target" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$elsewhere" -ts -agent "claude --resume"
  assert_file_contains "$log" $'-s\ttarget\t-n\t🏡 target\t-c\t'"$target_real"$'\tvim'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$target_real"$'\tclaude --resume'
  assert_file_not_contains "$log" $'env-agent'
  assert_file_not_contains "$log" $'split-window\t-v\t'
  assert_file_contains "$log" $'select-pane\t-t\t%1'

  log="$TEST_TMPDIR/tmux-all.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT='env-agent' TAW_FAKE_FZF_KEYS=alt-enter \
    TAW_FAKE_FZF_MATCH="$target" TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    TAW_RUN_PATH="$no_fzf_path" run_taw "$elsewhere" -ts
  assert_file_contains "$log" $'-s\ttarget\t-n\t🏡 target\t-c\t'"$target_real"$'\tvim'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$target_real"$'\tenv-agent'
  assert_file_contains "$log" $'split-window\t-v\t-P\t-F\t#{pane_id}\t-t\t%2\t-c\t'"$target_real"
  assert_file_contains "$log" $'select-pane\t-t\t%1'
}

test_picker_layout_keys_apply_to_branch_mode() {
  local repo worktree_real fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  log="$TEST_TMPDIR/tmux-branch.log"
  EDITOR=vim TAW_FAKE_FZF_KEYS=ctrl-s TAW_FAKE_FZF_MATCH=develop \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch -sh branch-shell
  worktree_real="$(cd "$repo/.worktrees/develop" && pwd -P)"
  assert_file_contains "$log" $'-s\trepo\t-n\t🏡 repo\t-c\t'"$worktree_real"$'\tbranch-shell'
  assert_file_not_contains "$log" $'\tvim'
  assert_file_not_contains "$log" $'split-window\t'
}

test_picker_layout_is_ignored_for_matching_window() {
  local repo repo_real worktree worktree_real fake_bin no_fzf_path log sessions panes

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/develop"
  make_git_repo "$repo"
  git -C "$repo" worktree add -q "$worktree" develop
  repo_real="$(cd "$repo" && pwd -P)"
  worktree_real="$(cd "$worktree" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'$1\trepo\t'"$repo_real"
  panes=$'@8\t%8\t'"$worktree_real"$'\n'

  EDITOR=vim TAW_AGENT=env-agent TAW_FAKE_FZF_KEYS=alt-enter \
    TAW_FAKE_FZF_MATCH=develop TAW_FAKE_TMUX_SESSIONS="$sessions" \
    TAW_FAKE_TMUX_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" run_taw "$repo" --mode=branch

  assert_file_contains "$log" $'select-window\t-t\t@8'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_not_contains "$log" $'new-window\t'
  assert_file_not_contains "$log" $'new-session\t'
  assert_file_not_contains "$log" $'split-window\t'
  assert_file_not_contains "$log" $'env-agent'
}

test_picker_layout_creates_window_in_existing_session() {
  local repo repo_real worktree worktree_real fake_bin no_fzf_path log sessions panes

  repo="$TEST_TMPDIR/repo"
  worktree="$repo/.worktrees/develop"
  make_git_repo "$repo"
  git -C "$repo" worktree add -q "$worktree" develop
  repo_real="$(cd "$repo" && pwd -P)"
  worktree_real="$(cd "$worktree" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  sessions=$'$1\trepo\t'"$repo_real"
  panes=$'@8\t%8\t'"$repo_real"$'\n'

  EDITOR=vim TAW_FAKE_FZF_KEYS=alt-z TAW_FAKE_FZF_MATCH=develop \
    TAW_FAKE_TMUX_SESSIONS="$sessions" TAW_FAKE_TMUX_PANES="$panes" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --mode=branch

  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\tdevelop\t-c\t'"$worktree_real"$'\tvim'
  assert_file_contains "$log" $'split-window\t-h\t-P\t-F\t#{pane_id}\t-t\t%1\t-c\t'"$worktree_real"
  assert_file_contains "$log" $'select-pane\t-t\t%1'
  assert_file_not_contains "$log" $'new-session\t'
}

test_picker_tab_cycles_both_modes_and_preserves_query() {
  local xdg projects_home repo target target_real fake_bin no_fzf_path log args_log
  local -a fzf_args

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$TEST_TMPDIR/repo"
  target="$projects_home/target"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"
  make_git_repo "$target"
  target_real="$(cd "$target" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_KEYS=$'tab\ntab\nnone' \
    TAW_FAKE_FZF_OUTPUT_QUERIES=$'needle\nneedle\nneedle' \
    TAW_FAKE_FZF_MATCH="$target" TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" -ts

  fzf_args=()
  while IFS= read -r fzf_arg; do
    fzf_args+=( "$fzf_arg" )
  done <"$args_log"
  assert_eq 3 "${#fzf_args[@]}" "expected one fzf invocation per visited mode"
  assert_string_contains "${fzf_args[0]}" $'--prompt=session> '
  assert_string_contains "${fzf_args[1]}" $'--prompt=branch> '
  assert_string_contains "${fzf_args[2]}" $'--prompt=session> '
  assert_string_contains "${fzf_args[1]}" '--query=needle'
  assert_string_contains "${fzf_args[2]}" '--query=needle'
  assert_file_contains "$log" $'-c\t'"$target_real"$'\tvim'
}

test_each_explicit_mode_can_cycle_from_its_start() {
  local xdg projects_home repo target fake_bin no_fzf_path mode expected match log args_log
  local -a fzf_args

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  repo="$TEST_TMPDIR/repo"
  target="$projects_home/target"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$repo"
  make_git_repo "$target"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"

  for mode in ts b; do
    case "$mode" in
      ts) expected=branch; match=develop ;;
      b) expected=session; match="$target" ;;
    esac
    log="$TEST_TMPDIR/tmux-$mode.log"
    args_log="$TEST_TMPDIR/fzf-args-$mode.log"
    XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_KEYS=$'tab\nnone' \
      TAW_FAKE_FZF_MATCH="$match" TAW_FZF_ARGS_LOG="$args_log" \
      TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$repo" --mode="$mode"

    fzf_args=()
    while IFS= read -r fzf_arg; do
      fzf_args+=( "$fzf_arg" )
    done <"$args_log"
    assert_eq 2 "${#fzf_args[@]}" "expected $mode to cycle once"
    assert_string_contains "${fzf_args[1]}" "--prompt=$expected> "
  done
}

test_session_selection_after_project_mode_replaces_context() {
  local xdg projects_home launch launch_worktree target target_worktree
  local fake_bin no_fzf_path log

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  launch="$(make_bare_wrapper "$TEST_TMPDIR/launch")"
  git --git-dir "$launch/.git" worktree add "$launch/main" main >/dev/null 2>&1
  launch_worktree="$(cd "$launch/main" && pwd -P)"
  target="$(make_bare_wrapper "$projects_home")"
  target_worktree="$target/.worktrees/main"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_FZF_KEYS=$'tab\nnone' \
    TAW_FAKE_FZF_MATCH="$target" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$launch_worktree" --mode=b

  assert_file_contains "$log" $'-c\t'"$(cd "$target_worktree" && pwd -P)"$'\tvim'
  assert_file_not_contains "$log" $'-c\t'"$launch_worktree"$'\tvim'
}

test_project_scoped_modes_remain_cycleable_outside_git() {
  local xdg projects_home target target_real elsewhere fake_bin no_fzf_path
  local log fzf_log args_log
  local -a fzf_args

  xdg="$TEST_TMPDIR/xdg"
  projects_home="$TEST_TMPDIR/projects"
  target="$projects_home/target"
  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$xdg/tmux-sessionizer" "$projects_home" "$elsewhere"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$projects_home" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  make_git_repo "$target"
  target_real="$(cd "$target" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  fzf_log="$TEST_TMPDIR/fzf.log"
  args_log="$TEST_TMPDIR/fzf-args.log"

  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_AGENT=ignored \
    TAW_FAKE_FZF_VERSION=0.52.1 \
    TAW_FAKE_FZF_KEYS=$'ctrl-s\ntab\nnone' \
    TAW_FAKE_FZF_OUTPUT_QUERIES=$'needle\nneedle\nneedle' \
    TAW_FAKE_TMUX_SESSIONS= TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FZF_ARGS_LOG="$args_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --mode=branch

  assert_file_contains "$fzf_log" $'Not in a Git project\tmessage\t\t\t'
  fzf_args=()
  while IFS= read -r fzf_arg; do
    fzf_args+=( "$fzf_arg" )
  done <"$args_log"
  assert_eq "3" "${#fzf_args[@]}" "expected informational rows to remain in branch mode"
  assert_string_contains "${fzf_args[0]}" '--prompt=branch> '
  assert_string_contains "${fzf_args[1]}" '--prompt=branch> '
  assert_string_contains "${fzf_args[2]}" '--prompt=session> '
  assert_string_contains "${fzf_args[0]}" \
    '--expect=tab,ctrl-s,ctrl-a,alt-z,alt-a,alt-enter'
  assert_string_contains "${fzf_args[1]}" '--query=needle'
  assert_file_not_contains "$args_log" ':transform:'
  assert_file_not_contains "$args_log" 'print('
  assert_file_contains "$log" $'-s\ttarget\t-n\t🏡 target\t-c\t'"$target_real"$'\tvim'
  assert_file_not_contains "$log" $'split-window\t'
  assert_file_not_contains "$log" 'ignored'
}

test_explicit_branch_picker_keeps_non_project_message_inert() {
  local elsewhere fake_bin no_fzf_path log args_log fzf_log

  elsewhere="$TEST_TMPDIR/elsewhere"
  mkdir -p "$elsewhere"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  args_log="$TEST_TMPDIR/fzf-args.log"
  fzf_log="$TEST_TMPDIR/fzf.log"

  EDITOR=vim TAW_FAKE_FZF_KEYS=$'\ncancel' \
    TAW_FAKE_FZF_MATCH='Not in a Git project' TAW_FZF_ARGS_LOG="$args_log" \
    TAW_FZF_INPUT_LOG="$fzf_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$elsewhere" --mode=branch

  assert_file_contains "$fzf_log" $'Not in a Git project\tmessage\t\t\t'
  assert_file_contains "$args_log" 'enter:transform:'
  assert_file_not_contains "$args_log" 'print(create)+accept'
  assert_no_tmux_work_window "$log"
}

test_explicit_picker_keeps_empty_modes_cycleable() {
  local xdg empty_search elsewhere unborn fake_bin log args_log fzf_log

  xdg="$TEST_TMPDIR/xdg"
  empty_search="$TEST_TMPDIR/empty"
  elsewhere="$TEST_TMPDIR/elsewhere"
  unborn="$TEST_TMPDIR/unborn"
  mkdir -p "$xdg/tmux-sessionizer" "$empty_search" "$elsewhere" "$unborn"
  printf 'TS_SEARCH_PATHS=("%s")\n' "$empty_search" >"$xdg/tmux-sessionizer/tmux-sessionizer.conf"
  git -C "$unborn" init -q -b main
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  make_fake_fzf "$fake_bin"
  args_log="$TEST_TMPDIR/fzf-args.log"

  log="$TEST_TMPDIR/tmux-session.log"
  fzf_log="$TEST_TMPDIR/fzf-session.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_SESSIONS= \
    TAW_FAKE_FZF_KEYS=$'ctrl-s\ntab\ncancel' TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FZF_ARGS_LOG="$args_log" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" run_taw "$elsewhere" --mode=session
  assert_file_contains "$fzf_log" $'Picker has no targets\tmessage\t\t\t'
  assert_file_contains "$args_log" 'load:transform:[ "$FZF_TOTAL_COUNT" -eq 0 ] && printf abort'
  assert_no_tmux_work_window "$log"

  log="$TEST_TMPDIR/tmux-branch.log"
  fzf_log="$TEST_TMPDIR/fzf-branch.log"
  XDG_CONFIG_HOME="$xdg" EDITOR=vim TAW_FAKE_TMUX_SESSIONS= \
    TAW_FAKE_FZF_KEYS=$'ctrl-s\ntab\ncancel' TAW_FZF_INPUT_LOG="$fzf_log" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$unborn" --mode=branch
  assert_file_contains "$fzf_log" $'Picker has no targets\tmessage\t\t\t'
  assert_no_tmux_work_window "$log"
}

test_invalid_picker_modes_and_combinations_are_rejected() {
  local repo fake_bin log output removed_mode

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if output="$(TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" --mode=nope 2>&1)"; then
    fail "expected unknown picker mode to fail"
  fi
  assert_string_contains "$output" "unknown picker mode: nope"

  for removed_mode in wt worktree; do
    if output="$(TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$repo" --mode="$removed_mode" 2>&1)"; then
      fail "expected removed picker mode to fail: $removed_mode"
    fi
    assert_string_contains "$output" "unknown picker mode: $removed_mode"
  done

  if output="$(TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" --mode=b -p "$repo" 2>&1)"; then
    fail "expected picker mode with -p to fail"
  fi
  assert_string_contains "$output" "picker mode cannot be combined"

  if output="$(TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" -ts --mode=b 2>&1)"; then
    fail "expected duplicate picker modes to fail"
  fi
  assert_string_contains "$output" "picker mode may only be specified once"
  assert_no_tmux_work_window "$log"
}

test_peer_creates_window_in_current_session() {
  local repo repo_real fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$7' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --peer -p "$repo"

  assert_file_contains "$log" $'display-message\t-p\t#{session_id}'
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$7:\t-n\trepo\t-c\t'"$repo_real"$'\tvim'
  assert_file_contains "$log" $'select-window\t-t\t@1'
  assert_file_not_contains "$log" $'new-session\t'
  assert_file_not_contains "$log" $'attach-session\t'
  assert_file_not_contains "$log" $'switch-client\t'
}

test_removed_peer_names_are_rejected() {
  local repo fake_bin log option output

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"

  for option in --periscope --ps --peri; do
    log="$TEST_TMPDIR/tmux-${option#--}.log"
    if output="$(
      TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
        run_taw "$repo" "$option" -p "$repo" 2>&1
    )"; then
      fail "expected removed peer option to fail: $option"
    fi
    assert_string_contains "$output" "unknown option: $option"
    assert_no_tmux_work_window "$log"
  done
}

test_peer_requires_current_tmux_before_resolution() {
  local repo fake_bin log output branch

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"
  branch="$(git -C "$repo" branch --show-current)"

  if output="$(
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$repo" --peer -p "$repo" develop 2>&1
  )"; then
    fail "expected peer outside tmux to fail"
  fi

  assert_eq "$branch" "$(git -C "$repo" branch --show-current)" \
    "expected peer to fail before checkout"
  assert_string_contains "$output" "--peer requires an active tmux client"
  assert_no_tmux_work_window "$log"
}

test_force_requires_peer() {
  local repo fake_bin log output

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  if output="$(
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
      run_taw "$repo" --force -p "$repo" 2>&1
  )"; then
    fail "expected standalone --force to fail"
  fi

  assert_string_contains "$output" "--force requires --peer"
  assert_no_tmux_work_window "$log"
}

test_peer_prefers_current_session_descendant_match() {
  local repo repo_real fake_bin no_fzf_path log panes

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  mkdir -p "$repo/src"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'$3\tother\t@30\t%30\t'"$repo_real"$'\n'
  panes+=$'$2\trepo\t@20\t%20\t'"$repo_real"$'\n'
  panes+=$'$1\tcurrent\t@10\t%10\t'"$repo_real"$'/src\n'

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_ALL_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --peer -p "$repo"

  assert_file_contains "$log" $'select-window\t-t\t@10'
  assert_file_not_contains "$log" $'select-pane\t-t\t%10'
  assert_file_not_contains "$log" $'link-window\t'
  assert_file_not_contains "$log" $'new-window\t'
}

test_peer_links_project_session_match() {
  local repo repo_real fake_bin no_fzf_path log panes

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'$3\tother\t@30\t%30\t'"$repo_real"$'\n'
  panes+=$'$2\trepo\t@20\t%20\t'"$repo_real"$'\n'

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_ALL_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --peer -p "$repo"

  assert_file_contains "$log" $'link-window\t-d\t-s\t@20\t-t\t$1:'
  assert_file_contains "$log" $'select-window\t-t\t@20'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_not_contains "$log" $'new-window\t'
}

test_peer_links_other_session_match() {
  local repo repo_real fake_bin no_fzf_path log panes

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'$3\tunrelated\t@30\t%30\t'"$repo_real"$'\n'

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_ALL_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --peer -p "$repo"

  assert_file_contains "$log" $'link-window\t-d\t-s\t@30\t-t\t$1:'
  assert_file_contains "$log" $'select-window\t-t\t@30'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_not_contains "$log" $'new-window\t'
}

test_peer_layout_conflict_requires_force() {
  local repo repo_real fake_bin no_fzf_path log panes output

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'$2\trepo\t@20\t%20\t'"$repo_real"$'\n'

  if output="$(
    EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
      TAW_FAKE_TMUX_ALL_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
      TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$repo" --peer -p "$repo" -ed "nvim ." 2>&1
  )"; then
    fail "expected peer layout conflict to fail"
  fi

  assert_string_contains "$output" "use --force to create a fresh layout"
  assert_file_not_contains "$log" $'link-window\t'
  assert_file_not_contains "$log" $'new-window\t'

  : >"$log"
  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_ALL_PANES="$panes" TAW_FAKE_TMUX_BIN="$fake_bin" \
    TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --peer --force -p "$repo" -ed "nvim ."

  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\trepo\t-c\t'"$repo_real"$'\tnvim .'
  assert_file_not_contains "$log" $'list-panes\t-a'
  assert_file_not_contains "$log" $'link-window\t'
}

test_peer_taw_agent_conflict_requires_force() {
  local repo repo_real fake_bin no_fzf_path log panes output

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'$2\trepo\t@20\t%20\t'"$repo_real"$'\n'

  if output="$(
    TAW_AGENT=claude EDITOR=vim TAW_TEST_TMUX=/tmp/tmux \
      TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' TAW_FAKE_TMUX_ALL_PANES="$panes" \
      TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
      run_taw "$repo" --peer -p "$repo" 2>&1
  )"; then
    fail "expected peer TAW_AGENT conflict to fail"
  fi

  assert_string_contains "$output" "use --force to create a fresh layout"
  assert_file_not_contains "$log" $'link-window\t'
  assert_file_not_contains "$log" $'new-window\t'
}

test_peer_normal_branch_resolution_is_unchanged() {
  local current_repo repo fake_bin no_fzf_path log

  current_repo="$TEST_TMPDIR/current"
  repo="$TEST_TMPDIR/repo"
  make_git_repo "$current_repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$current_repo" --peer "$repo" develop

  assert_eq "develop" "$(git -C "$repo/.worktrees/develop" branch --show-current)" \
    "expected peer to create the requested worktree"
  assert_eq "main" "$(git -C "$repo" branch --show-current)" \
    "expected peer to preserve the primary worktree branch"
  assert_eq "main" "$(git -C "$current_repo" branch --show-current)" \
    "expected peer not to treat target arguments as current-project branches"
  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:'
  assert_file_not_contains "$log" $'new-session\t'
}

test_peer_single_positional_targets_project_inside_repo() {
  local current_repo target target_real fake_bin no_fzf_path log

  current_repo="$TEST_TMPDIR/current"
  target="$TEST_TMPDIR/target"
  make_git_repo "$current_repo"
  make_git_repo "$target"
  target_real="$(cd "$target" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$current_repo" --peer "$target"

  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\ttarget\t-c\t'"$target_real"$'\tvim'
}

test_peer_positional_project_accepts_branch_flag() {
  local current_repo target fake_bin no_fzf_path log

  current_repo="$TEST_TMPDIR/current"
  target="$TEST_TMPDIR/target"
  make_git_repo "$current_repo"
  make_git_repo "$target"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$current_repo" --peer "$target" -b develop

  assert_eq "develop" "$(git -C "$target/.worktrees/develop" branch --show-current)" \
    "expected -b to create a worktree in the positional peer project"
  assert_eq "main" "$(git -C "$target" branch --show-current)" \
    "expected the target primary worktree branch to remain unchanged"
  assert_eq "main" "$(git -C "$current_repo" branch --show-current)" \
    "expected the invoking project branch to remain unchanged"
}

test_peer_without_positionals_uses_current_project() {
  local repo repo_real fake_bin no_fzf_path log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  repo_real="$(cd "$repo" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_TEST_TMUX=/tmp/tmux TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$repo" --peer

  assert_file_contains "$log" $'new-window\t-d\t-P\t-F\t#{window_id} #{pane_id}\t-t\t$1:\t-n\trepo\t-c\t'"$repo_real"$'\tvim'
}

test_non_peer_positional_keeps_current_project_branch_shorthand() {
  local repo fake_bin log

  repo="$TEST_TMPDIR/repo"
  make_git_repo "$repo"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  log="$TEST_TMPDIR/tmux.log"

  EDITOR=vim TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" \
    run_taw "$repo" develop

  assert_eq "develop" "$(git -C "$repo/.worktrees/develop" branch --show-current)" \
    "expected ordinary positional shorthand to create a managed worktree"
  assert_eq "main" "$(git -C "$repo" branch --show-current)" \
    "expected ordinary positional shorthand to preserve the root branch"
}

test_peer_links_resolved_bare_worktree() {
  local current_repo project worktree worktree_real fake_bin no_fzf_path log panes

  current_repo="$TEST_TMPDIR/current"
  make_git_repo "$current_repo"
  project="$(make_bare_wrapper "$TEST_TMPDIR/bare")"
  git --git-dir "$project/.git" worktree add -b hallamshire-hotel-all-day \
    "$project/hallamshire-hotel-all-day" develop >/dev/null 2>&1
  worktree="$project/hallamshire-hotel-all-day"
  worktree_real="$(cd "$worktree" && pwd -P)"
  fake_bin="$(make_fake_tmux "$TEST_TMPDIR/fake")"
  no_fzf_path="$(make_path_without_fzf "$fake_bin")"
  log="$TEST_TMPDIR/tmux.log"
  panes=$'$2\tproject\t@20\t%20\t'"$worktree_real"$'\n'

  PROJECTS_HOME="$TEST_TMPDIR/bare" EDITOR=vim TAW_TEST_TMUX=/tmp/tmux \
    TAW_FAKE_TMUX_CURRENT_SESSION_ID='$1' TAW_FAKE_TMUX_ALL_PANES="$panes" \
    TAW_FAKE_TMUX_BIN="$fake_bin" TAW_TMUX_LOG="$log" TAW_RUN_PATH="$no_fzf_path" \
    run_taw "$current_repo" --peer project hallamshire-hotel-all-day

  assert_file_contains "$log" $'link-window\t-d\t-s\t@20\t-t\t$1:'
  assert_file_contains "$log" $'select-window\t-t\t@20'
  assert_file_not_contains "$log" $'select-pane\t'
  assert_file_not_contains "$log" $'new-window\t'
  assert_eq "main" "$(git -C "$current_repo" branch --show-current)" \
    "expected the invoking project branch to remain unchanged"
}


test_global_gitignore_excludes_managed_worktrees() {
  local repo="$TEST_TMPDIR/repo"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

  git init -q --template= "$repo"
  git -C "$repo" -c core.excludesFile="$REPO_ROOT/home/.config/git/ignore" \
    check-ignore -q .worktrees/branch/file
}

test_removed_convert_option_is_rejected() {
  local project output

  project="$(make_bare_wrapper "$TEST_TMPDIR")"

  if output="$(run_taw "$TEST_TMPDIR" --convert "$project" 2>&1)"; then
    fail "expected taw to reject the removed conversion option"
  fi

  assert_string_contains "$output" "taw: unknown option: --convert"
  assert_eq "true" "$(git --git-dir "$project/.git" rev-parse --is-bare-repository)" \
    "expected taw not to mutate the repository"
}


test_case "taw: creates tmux layout with overrides and shell panes" \
  test_layout_with_overrides_and_shell_panes
test_case "taw: new-session window uses home emoji and session name regardless of icon style" \
  test_new_session_window_uses_home_and_session_name
test_case "taw: real tmux does not prefix-match session names" \
  test_real_tmux_prefix_session_does_not_count_as_exact_match
test_case "taw: real tmux preserves dotted names and uses created session IDs" \
  test_real_tmux_preserves_dotted_name_and_uses_created_session_id
test_case "taw: real tmux distinguishes dotted and underscore session names" \
  test_real_tmux_distinguishes_dotted_and_underscore_names
test_case "taw: real tmux preserves active pane when reusing a window" \
  test_real_tmux_existing_window_preserves_active_pane
test_case "taw: global gitignore excludes managed worktrees" \
  test_global_gitignore_excludes_managed_worktrees
test_case "taw: removed convert option is rejected" \
  test_removed_convert_option_is_rejected
test_case "taw: peer creates in current session" \
  test_peer_creates_window_in_current_session
test_case "taw: removed peer names are rejected" \
  test_removed_peer_names_are_rejected
test_case "taw: peer requires current tmux before resolution" \
  test_peer_requires_current_tmux_before_resolution
test_case "taw: force requires peer" \
  test_force_requires_peer
test_case "taw: peer prefers current session descendant match" \
  test_peer_prefers_current_session_descendant_match
test_case "taw: peer links project session match" \
  test_peer_links_project_session_match
test_case "taw: peer links other session match" \
  test_peer_links_other_session_match
test_case "taw: peer layout conflict requires force" \
  test_peer_layout_conflict_requires_force
test_case "taw: peer TAW_AGENT conflict requires force" \
  test_peer_taw_agent_conflict_requires_force
test_case "taw: peer preserves normal branch resolution" \
  test_peer_normal_branch_resolution_is_unchanged
test_case "taw: peer single positional targets project inside repo" \
  test_peer_single_positional_targets_project_inside_repo
test_case "taw: peer positional project accepts branch flag" \
  test_peer_positional_project_accepts_branch_flag
test_case "taw: peer without positionals uses current project" \
  test_peer_without_positionals_uses_current_project
test_case "taw: ordinary positional keeps current project branch shorthand" \
  test_non_peer_positional_keeps_current_project_branch_shorthand
test_case "taw: peer links resolved bare worktree" \
  test_peer_links_resolved_bare_worktree
test_case "taw: TAW_AGENT whitespace defaults to codex" \
  test_taw_agent_whitespace_only_defaults_to_codex
test_case "taw: TAW_AGENT env override trims whitespace" \
  test_taw_agent_env_override_uses_trimmed_value
test_case "taw: TAW_AGENT env disables existing window reuse" \
  test_taw_agent_env_disables_existing_window_reuse
test_case "taw: existing session selects new window before attach" \
  test_existing_session_adds_window_and_selects_it_before_attach
test_case "taw: reuses existing worktree window" \
  test_existing_worktree_window_is_reused
test_case "taw: named branch creates normal repo worktree" \
  test_named_branch_checks_out_normal_repo
test_case "taw: normal repo no explicit branch uses picker" \
  test_normal_repo_no_explicit_branch_uses_picker_and_tracks_remote_branch
test_case "taw: normal repo picker lists deduped branches" \
  test_normal_repo_picker_lists_deduped_branches
test_case "taw: branch picker loads remotes once" \
  test_branch_picker_loads_remotes_once
test_case "taw: normal repo no explicit branch without fzf opens unchanged" \
  test_normal_repo_no_explicit_branch_without_fzf_opens_repo_unchanged
test_case "taw: normal linked worktree resolves primary project" \
  test_normal_linked_worktree_resolves_primary_project
test_case "taw: normal repo picker cancel returns success" \
  test_normal_repo_picker_cancel_returns_success_without_tmux
test_case "taw: normal repo picker error fails" \
  test_normal_repo_picker_error_fails_without_tmux
test_case "taw: explicit normal origin/topic local branch wins" \
  test_explicit_normal_origin_topic_local_branch_wins_over_remote
test_case "taw: remote topic collision in new worktree" test_remote_topic_collision_new_worktree
test_case "taw: remote topic collision in existing worktree" test_remote_topic_collision_existing_worktree
test_case "taw: explicit normal longest remote prefix resolves" \
  test_explicit_normal_longest_remote_prefix_resolves_to_nested_remote_branch
test_case "taw: explicit normal remote-only branch tracks upstream" \
  test_explicit_normal_branch_resolves_remote_only_by_branch_name
test_case "taw: explicit normal stale unconfigured remote ref is ignored" \
  test_explicit_normal_branch_ignores_stale_unconfigured_remote_ref
test_case "taw: explicit normal configured remote prefix missing ref fails" \
  test_explicit_normal_configured_remote_prefix_missing_ref_fails
test_case "taw: explicit normal refs/remotes prefix is rejected" \
  test_explicit_normal_branch_rejects_refs_remotes_prefix
test_case "taw: -p resolves from PROJECTS_HOME" \
  test_project_arg_resolves_from_projects_home
test_case "taw: direct -p path precedes PROJECTS_HOME" \
  test_project_arg_direct_path_precedes_projects_home
test_case "taw: plain -p path opens plain project" \
  test_project_arg_plain_path_opens_plain_project
test_case "taw: plain project picker target opens plain directory" \
  test_plain_project_picker_target_opens_plain_directory
test_case "taw: plain project rejects branch and operands" \
  test_plain_project_rejects_branch_and_operands
test_case "taw: -p preserves invoking shell cwd" \
  test_project_arg_preserves_invoking_shell_cwd
test_case "taw: -p GitHub URL clones and opens project" \
  test_project_arg_github_url_clones_and_opens_project
test_case "taw: -p URL allows explicit bare clone" \
  test_project_arg_url_allows_explicit_bare_clone
test_case "taw: -p resolves by tmux session name" \
  test_project_arg_resolves_by_tmux_session_name
test_case "taw: -p resolves by tmux session path basename" \
  test_project_arg_resolves_by_tmux_session_path_basename
test_case "taw: -p exact tmux match failure does not fallback" \
  test_project_arg_exact_tmux_match_failure_does_not_fallback
test_case "taw: unresolved -p refusal makes no mutation" \
  test_project_arg_unresolved_create_refusal_makes_no_mutation
test_case "taw: unresolved -p rejects invalid create kind" \
  test_project_arg_unresolved_rejects_invalid_create_kind
test_case "taw: unresolved -p creates plain, repo, and bare projects" \
  test_unresolved_project_flag_creates_plain_repo_and_bare_projects
test_case "taw: prompt input creates repo project" \
  test_prompt_input_unresolved_creates_repo_project
test_case "taw: outside positional shorthand creates repo project" \
  test_outside_positional_unresolved_creates_repo_project
test_case "taw: unresolved repo and bare branch targets create worktrees" \
  test_unresolved_branch_target_creates_worktree
test_case "taw: unresolved creation rejects checkout shorthand before mkdir" \
  test_unresolved_creation_rejects_checkout_shorthand_before_mkdir
test_case "taw: unresolved creation rejects invalid repo and bare names" \
  test_unresolved_project_creation_rejects_invalid_repo_and_bare_names_before_mkdir
test_case "taw: unresolved creation rejects two pending operands before mkdir" \
  test_unresolved_project_creation_rejects_two_pending_operands_before_mkdir
test_case "taw: bare creation rejects escape and absolute worktree inputs before mkdir" \
  test_bare_creation_rejects_escape_and_absolute_worktree_inputs_before_mkdir
test_case "taw: bare creation pending worktree path becomes branch" \
  test_bare_creation_pending_worktree_path_becomes_branch
test_case "taw: URL clone failure does not prompt create" \
  test_url_clone_failure_does_not_prompt_create
test_case "taw: existing file and broken symlink fail without create prompt" \
  test_existing_file_and_broken_symlink_fail_without_create_prompt
test_case "taw: PROJECTS_HOME file and broken symlink fail without create prompt" \
  test_projects_home_file_and_broken_symlink_fail_without_create_prompt
test_case "taw: outside promotion uses single positional as project arg" \
  test_outside_promotion_uses_single_positional_as_project_arg
test_case "taw: outside promotion uses project and operand positionals" \
  test_outside_promotion_uses_project_and_operand_positionals
test_case "taw: outside promotion rejects -b outside a project" \
  test_outside_promotion_rejects_branch_flag
test_case "taw: creates bare worktree from positional base ref" \
  test_creates_bare_worktree_from_positional_base_ref
test_case "taw: creates bare worktree from positional path branch" \
  test_creates_bare_worktree_from_positional_path_branch
test_case "taw: bare positional worktree supports -sh= command" \
  test_bare_positional_worktree_supports_shell_equals_command
test_case "taw: shell option skips existing window reuse" \
  test_shell_option_skips_existing_window_reuse
test_case "taw: positional base ref overrides named branch" \
  test_positional_base_ref_overrides_named_branch
test_case "taw: supports bare child not named .git" \
  test_supports_bare_child_not_named_git
test_case "taw: conventional bare clone places worktrees outside git dir" \
  test_conventional_bare_clone_places_worktrees_outside_git_dir
test_case "taw: conventional bare worktree detection keeps project root" \
  test_conventional_bare_worktree_detection_keeps_project_root
test_case "taw: bare project without worktree opens default branch worktree" \
  test_bare_project_without_worktree_opens_default_branch_worktree
test_case "taw: bare local origin/topic HEAD wins with and without competing defaults" \
  test_bare_local_origin_head_preserves_branch_name
test_case "taw: bare default worktree reuses existing window" \
  test_bare_default_worktree_window_is_reused
test_case "taw: bare project without default falls back to master" \
  test_bare_project_without_default_falls_back_to_master
test_case "taw: bare project with only origin HEAD creates local default worktree" \
  test_bare_project_origin_head_only_creates_local_default_worktree
test_case "taw: bare nonlocal HEAD falls back to origin HEAD" \
  test_bare_nonlocal_head_does_not_select_local_namesake
test_case "taw: bare picker preserves custom HEAD default" \
  test_bare_picker_preserves_custom_head_default
test_case "taw: bare default worktree fails when refs exist but no default resolves" \
  test_bare_zero_worktree_fails_when_refs_exist_but_no_default_resolves
test_case "taw: bare default worktree fails when only tag ref exists" \
  test_bare_zero_worktree_fails_when_only_tag_ref_exists
test_case "taw: bare picker lists deduped branches" \
  test_bare_picker_lists_deduped_branches
test_case "taw: bare picker remote branch creates local worktree" \
  test_bare_picker_remote_branch_creates_local_worktree
test_case "taw: bare picker prefers origin for duplicate remotes" \
  test_bare_picker_prefers_origin_for_duplicate_remotes
test_case "taw: bare picker strips slash remote names" \
  test_bare_picker_strips_slash_remote_names
test_case "taw: bare picker cancel returns success" \
  test_bare_picker_cancel_returns_success_without_tmux
test_case "taw: bare picker without fzf falls back to default" \
  test_bare_picker_without_fzf_falls_back_to_default_worktree
test_case "taw: bare picker error fails" \
  test_bare_picker_error_fails_without_tmux
test_case "taw: bare remote-only branch tracks upstream" \
  test_bare_remote_only_branch_sets_upstream_tracking
test_case "taw: bare zero worktree uses head branch when no refs exist" \
  test_bare_zero_worktree_uses_head_branch_when_no_refs_exist
test_case "taw: bare project -b opens branch worktree" \
  test_bare_project_named_branch_without_worktree_opens_branch_worktree
test_case "taw: explicit bare worktree subdir with -b opens project root worktree" \
  test_explicit_bare_worktree_subdir_with_branch_opens_project_root_worktree
test_case "taw: explicit bare worktree subdir without operands opens containing worktree root" \
  test_explicit_bare_worktree_subdir_without_operands_opens_containing_worktree_root
test_case "taw: explicit bare worktree root without operands opens containing worktree root" \
  test_explicit_bare_worktree_root_without_operands_opens_containing_worktree_root
test_case "taw: bare branch picker opens existing default branch worktree" \
  test_bare_branch_picker_opens_existing_default_branch_worktree
test_case "taw: managed worktree destinations reject redirected creation" \
  test_managed_worktree_destinations_reject_redirected_creation
test_case "taw: managed worktree destinations reuse registered external branch" \
  test_managed_worktree_destinations_reuse_registered_external_branch
test_case "taw: bare project branch with slash creates nested worktree" \
  test_bare_project_branch_with_slash_creates_nested_worktree
test_case "taw: bare project local slash base ref stays local" \
  test_bare_project_local_slash_base_ref_stays_local
test_case "taw: bare project invalid branch does not create parent dirs" \
  test_bare_project_invalid_branch_does_not_create_parent_dirs
test_case "taw: bare project relative worktree escape is rejected" \
  test_bare_project_relative_worktree_escape_is_rejected
test_case "taw: bare project absolute worktree path must stay under wrapper" \
  test_bare_project_absolute_worktree_path_must_stay_under_wrapper
test_case "taw: bare project dot-segment worktree paths are rejected" \
  test_bare_project_dot_segment_worktree_paths_are_rejected
test_case "taw: normal repo creates worktree from single positional" \
  test_normal_repo_checks_out_branch_from_single_positional
test_case "taw: normal repo positional remote-only branch tracks upstream" \
  test_normal_repo_single_positional_tracks_remote_only_branch
test_case "taw: normal repo positional remote branch preserves narrow fetch refspec" \
  test_normal_repo_positional_remote_branch_preserves_narrow_fetch_refspec
test_case "taw: normal repo positional remote branch preserves multiple fetch refspecs" \
  test_normal_repo_positional_remote_branch_preserves_multiple_fetch_refspecs
test_case "taw: normal repo positional remote branch adds missing fetch refspec" \
  test_normal_repo_positional_remote_branch_adds_missing_fetch_refspec
test_case "taw: normal repo remote-prefixed positional uses resolved branch" \
  test_normal_repo_remote_prefixed_positional_uses_resolved_branch
test_case "taw: normal repo positional missing configured remote ref fails" \
  test_normal_repo_positional_missing_configured_remote_ref_fails
test_case "taw: normal repo positional rejects refs/remotes prefix" \
  test_normal_repo_positional_rejects_refs_remotes_prefix
test_case "taw: positional branch uses local HEAD named like a remote ref" \
  test_positional_branch_uses_local_head_named_like_remote_ref
test_case "taw: normal repo positional unresolved slash branch uses HEAD" \
  test_normal_repo_positional_unresolved_slash_branch_uses_head
test_case "taw: normal repo accepts worktree path and base ref" \
  test_normal_repo_rejects_two_positional_operands
test_case "taw: rejects managed paths in the primary checkout" \
  test_rejects_managed_paths_in_primary_checkout
test_case "taw: rejects unrelated git repo at worktree path" \
  test_rejects_unrelated_git_repo_at_worktree_path
test_case "taw: rejects empty required command values" \
  test_rejects_empty_required_command_values
test_case "taw: existing worktree branch switch prompts" \
  test_existing_worktree_branch_switch_prompts
test_case "taw: existing normal worktree preserves remote fetch refspecs" \
  test_existing_normal_worktree_remote_branch_preserves_fetch_refspecs
test_case "taw: existing worktree without base uses project head" \
  test_existing_worktree_without_base_uses_project_head
test_case "taw: rejects empty project and branch values" \
  test_rejects_empty_project_and_branch_values
test_case "taw: prompts for repo path outside git" \
  test_prompts_for_existing_repo_when_not_inside_git
test_case "taw: debug option prints state snapshot" \
  test_debug_option_prints_state_snapshot
test_case "taw: prompted project resolves from PROJECTS_HOME" \
  test_prompted_project_resolves_from_projects_home
test_case "taw: non-git child under bare wrapper prompts for project" \
  test_non_git_child_under_bare_wrapper_prompts_for_project
test_case "taw: non-git parent with bare wrapper child prompts for project" \
  test_non_git_parent_with_bare_wrapper_child_prompts_for_project
test_case "taw: current bare wrapper auto-detects without prompt" \
  test_current_bare_wrapper_auto_detects_without_prompt
test_case "taw: empty project prompt opens tmux-sessionizer project picker" \
  test_empty_prompt_selects_project_from_tmux_sessionizer_config
test_case "taw: empty project prompt mentions fzf" \
  test_empty_project_prompt_mentions_fzf
test_case "taw: project picker uses Zsh directory traversal" \
  test_project_picker_uses_zsh_directory_traversal
test_case "taw: session picker abbreviates named directory paths" \
  test_session_picker_abbreviates_named_directory_paths
test_case "taw: session picker works without named directory file" \
  test_session_picker_works_without_named_directory_file
test_case "taw: project picker skips control characters in paths" \
  test_project_picker_skips_control_characters_in_discovered_paths
test_case "taw: project picker rejects control characters in tmux sessions" \
  test_project_picker_rejects_control_characters_in_tmux_sessions
test_case "taw: project picker rejects shifted dashboard markers" \
  test_project_picker_rejects_shifted_dashboard_marker
test_case "taw: project picker batches tmux session metadata" \
  test_project_picker_batches_tmux_session_metadata
test_case "taw: project picker hides owned dashboard sessions only" \
  test_project_picker_hides_owned_dashboard_sessions_only
test_case "taw: project picker shows Unicode agent states and priority" \
  test_project_picker_shows_unicode_agent_states_and_priority
test_case "taw: project picker shows Nerd Font agent states" \
  test_project_picker_shows_nerd_agent_states
test_case "taw: project picker auto-detects agent icons" \
  test_project_picker_auto_detects_agent_icons
test_case "taw: project picker rejects invalid icon style" \
  test_project_picker_rejects_invalid_icon_style
test_case "taw: explicit picker prefetches mode snapshots" \
  test_explicit_picker_prefetches_mode_snapshots
test_case "taw: explicit picker starts fzf before rows finish" \
  test_explicit_picker_starts_fzf_before_rows_finish
test_case "taw: explicit picker handles early fzf exit" \
  test_explicit_picker_handles_early_fzf_exit
test_case "taw: explicit picker cancels while active producer is idle" \
  test_explicit_picker_cancels_while_active_producer_is_idle
test_case "taw: project picker skips unsafe current tmux session" \
  test_project_picker_skips_unsafe_current_tmux_session
test_case "taw: empty project prompt picker resolves tmux session rows" \
  test_empty_prompt_project_picker_resolves_tmux_session_row
test_case "taw: project picker tmux row preserves active window inside tmux" \
  test_project_picker_tmux_row_preserves_active_window_inside_tmux
test_case "taw: project picker tmux row links active window with peer" \
  test_project_picker_tmux_row_links_active_window_with_peer
test_case "taw: project picker tmux row reuses linked active window with peer" \
  test_project_picker_tmux_row_reuses_linked_active_window_with_peer
test_case "taw: project picker tmux row uses session identity" \
  test_project_picker_tmux_row_uses_session_identity
test_case "taw: project picker tmux row ignores PROJECTS_HOME collision" \
  test_project_picker_tmux_row_ignores_projects_home_collision
test_case "taw: project picker tmux row fails if session disappears" \
  test_project_picker_tmux_row_fails_if_session_disappears
test_case "taw: project picker tmux row rejects same-name replacement" \
  test_project_picker_tmux_row_rejects_same_name_replacement
test_case "taw: project picker tmux row rejects replacement after revalidation" \
  test_project_picker_tmux_row_rejects_replacement_after_revalidation
test_case "taw: empty project prompt picker cancel returns without tmux window" \
  test_empty_prompt_project_picker_cancel_returns_without_tmux_window
test_case "taw: project prompt terminal input" test_project_prompt_terminal
test_case "taw: project prompt escape returns without tmux window" \
  test_project_prompt_escape_returns_without_tmux_window
test_case "taw: project picker flag bypasses current repo detection" \
  test_project_picker_flag_bypasses_current_repo_detection
test_case "taw: project picker flag cancel returns without tmux window" \
  test_project_picker_flag_cancel_returns_without_tmux_window
test_case "taw: project picker flag error fails without tmux window" \
  test_project_picker_flag_error_fails_without_tmux_window
test_case "taw: project picker flag ignores TAW_AGENT without explicit agent" \
  test_project_picker_flag_ignores_taw_agent_without_explicit_agent
test_case "taw: project picker flag opens bare wrapper default worktree without second picker" \
  test_project_picker_flag_opens_bare_wrapper_default_worktree_without_second_picker
test_case "taw: project picker aliases reject project, branch, and positionals" \
  test_project_picker_aliases_reject_project_branch_and_positionals
test_case "taw: explicit picker mode aliases are accepted" \
  test_explicit_picker_mode_aliases_are_accepted
test_case "taw: session mode aliases use project picker" \
  test_session_mode_aliases_use_project_picker
test_case "taw: branch picker marks assigned and omits current worktree" \
  test_branch_picker_marks_assigned_and_omits_current_worktree
test_case "taw: branch picker skips control characters in worktree paths" \
  test_branch_picker_skips_control_characters_in_worktree_paths
test_case "taw: branch picker preserves spaces and Unicode in worktree paths" \
  test_branch_picker_preserves_spaces_and_unicode_in_worktree_paths
test_case "taw: branch mode opens existing worktree without checkout" \
  test_branch_mode_opens_existing_worktree_without_checkout
test_case "taw: branch mode reuses window for assigned worktree" \
  test_branch_mode_reuses_window_for_assigned_worktree
test_case "taw: branch mode creates unassigned normal worktree" \
  test_branch_mode_creates_unassigned_normal_worktree
test_case "taw: branch picker creates new normal worktree from default branch" \
  test_branch_picker_creates_new_normal_worktree_from_default_branch
test_case "taw: branch picker creates from main when primary is on feature" \
  test_branch_picker_creates_from_main_when_primary_is_on_feature
test_case "taw: branch picker creates with no alternate rows" \
  test_branch_picker_creates_with_no_alternate_rows
test_case "taw: branch picker creates first branch in unborn repo" \
  test_branch_picker_creates_first_branch_in_unborn_repo
test_case "taw: explicit branch picker rechecks query against remote refs" \
  test_explicit_branch_picker_rechecks_query_against_remote_refs
test_case "taw: automatic branch picker rechecks qualified remote queries" \
  test_automatic_branch_picker_rechecks_qualified_remote_queries
test_case "taw: explicit branch picker rejects missing configured remote query" \
  test_explicit_branch_picker_rejects_missing_configured_remote_query
test_case "taw: automatic branch picker rejects missing configured remote query" \
  test_automatic_branch_picker_rejects_missing_configured_remote_query
test_case "taw: branch picker rejects checkout shorthand query" \
  test_branch_picker_rejects_checkout_shorthand_query
test_case "taw: explicit branch picker rejects fully qualified remote query" \
  test_explicit_branch_picker_rejects_fully_qualified_remote_query
test_case "taw: automatic branch picker rejects fully qualified remote query" \
  test_automatic_branch_picker_rejects_fully_qualified_remote_query
test_case "taw: legacy empty branch picker falls back to primary worktree" \
  test_legacy_empty_branch_picker_falls_back_to_primary_worktree
test_case "taw: explicit branch picker creates new bare worktree from default branch" \
  test_explicit_branch_picker_creates_new_bare_worktree_from_default_branch
test_case "taw: picker creation honors local autoSetupMerge" \
  test_picker_creation_honors_local_auto_setup_merge
test_case "taw: picker creation from remote default does not track default" \
  test_picker_creation_from_remote_default_does_not_track_default
test_case "taw: picker creation from remote default wins over tag" \
  test_picker_creation_from_remote_default_wins_over_tag
test_case "taw: bare picker preserves detached HEAD branch default" \
  test_bare_picker_preserves_detached_head_branch_default
test_case "taw: bare picker detached HEAD branch wins over tag" \
  test_bare_picker_detached_head_branch_wins_over_tag
test_case "taw: bare picker detached HEAD keeps heads-prefixed branch" \
  test_bare_picker_detached_head_keeps_heads_prefixed_branch
test_case "taw: branch picker rejects invalid new branch before mutation" \
  test_branch_picker_rejects_invalid_new_branch_before_mutation
test_case "taw: branch mode tolerates dirty primary checkout" \
  test_branch_mode_creates_worktree_with_dirty_primary_checkout
test_case "taw: branch mode creates tracking remote worktree" \
  test_branch_mode_creates_tracking_worktree_for_remote_branch
test_case "taw: branch mode creates unassigned bare worktree" \
  test_branch_mode_creates_unassigned_bare_worktree
test_case "taw: picker selects fzf bindings by version" \
  test_picker_selects_fzf_bindings_by_version
test_case "taw: picker enter transform parses empty fzf placeholder" \
  test_picker_enter_transform_parses_empty_fzf_placeholder
test_case "taw: legacy picker reports producer failure before fzf" \
  test_legacy_picker_reports_producer_failure_before_fzf
test_case "taw: picker acceptance keys select layouts" \
  test_picker_accept_keys_select_layouts
test_case "taw: picker layout keys apply to branch mode" \
  test_picker_layout_keys_apply_to_branch_mode
test_case "taw: picker layout is ignored for matching window" \
  test_picker_layout_is_ignored_for_matching_window
test_case "taw: picker layout creates window in existing session" \
  test_picker_layout_creates_window_in_existing_session
test_case "taw: picker tab cycles both modes and preserves query" \
  test_picker_tab_cycles_both_modes_and_preserves_query
test_case "taw: each explicit mode can cycle from its start" \
  test_each_explicit_mode_can_cycle_from_its_start
test_case "taw: session selection after project mode replaces context" \
  test_session_selection_after_project_mode_replaces_context
test_case "taw: project-scoped modes remain cycleable outside git" \
  test_project_scoped_modes_remain_cycleable_outside_git
test_case "taw: explicit branch picker keeps non-project message inert" \
  test_explicit_branch_picker_keeps_non_project_message_inert
test_case "taw: explicit picker keeps empty modes cycleable" \
  test_explicit_picker_keeps_empty_modes_cycleable
test_case "taw: invalid picker modes and combinations are rejected" \
  test_invalid_picker_modes_and_combinations_are_rejected

test_case "taw: picker worktree removal explicit clears query" \
  test_picker_worktree_removal_explicit_clears_query
test_case "taw: picker worktree removal automatic preserves Unicode paths" \
  test_picker_worktree_removal_automatic_unicode
test_case "taw: picker worktree removal supports bare repositories" \
  test_picker_worktree_removal_bare
test_case "taw: picker worktree removal supports legacy fzf" \
  test_picker_worktree_removal_legacy
test_case "taw: picker worktree removal refuses dirty files" \
  test_picker_worktree_removal_refuses_dirty
test_case "taw: picker worktree removal refuses untracked files" \
  test_picker_worktree_removal_refuses_untracked
test_case "taw: picker worktree removal refuses locked worktrees" \
  test_picker_worktree_removal_refuses_locked
test_case "taw: picker worktree removal refuses pane at target" \
  test_picker_worktree_removal_refuses_pane
test_case "taw: picker worktree removal refuses descendant pane" \
  test_picker_worktree_removal_refuses_descendant
test_case "taw: picker worktree removal refuses inspection failure" \
  test_picker_worktree_removal_refuses_inspection_failure
test_case "taw: picker worktree removal refuses malformed pane data" \
  test_picker_worktree_removal_refuses_malformed_panes
test_case "taw: picker worktree removal refuses primary worktree" \
  test_picker_worktree_removal_refuses_primary
test_case "taw: picker worktree removal refuses invoking worktree" \
  test_picker_worktree_removal_refuses_invoking
test_case "taw: picker worktree removal refuses stale assignment" \
  test_picker_worktree_removal_refuses_stale
test_case "taw: picker worktree removal allows sibling pane path" \
  test_picker_worktree_removal_allows_sibling_path
test_case "taw: picker worktree removal ignores unassigned branch" \
  test_picker_worktree_removal_unassigned_is_inert
test_case "taw: picker worktree removal supports explicit legacy fzf" \
  test_picker_worktree_removal_legacy_explicit
test_case "taw: picker worktree removal refreshes after early acceptance" \
  test_picker_worktree_removal_early_accept
test_case "taw: picker stops pending branch publication on refresh and cancellation" \
  test_picker_stops_pending_publications
test_case "taw: picker worktree removal transform ignores absent targets" \
  test_picker_worktree_removal_transform_is_inert
test_case "taw: picker worktree removal ignores remote and message rows" \
  test_picker_worktree_removal_remote_and_message_are_inert
test_case "taw: picker worktree removal is unavailable in session mode" \
  test_picker_worktree_removal_session_has_no_shortcut
test_case "taw: legacy removal without selection keeps explicit picker open" \
  test_legacy_removal_without_selection_explicit
test_case "taw: legacy removal without selection keeps automatic picker open" \
  test_legacy_removal_without_selection_automatic

test_case "taw: branch mode ignores workmux sidebar in normal and peer mode" \
  test_branch_mode_ignores_workmux_sidebar
