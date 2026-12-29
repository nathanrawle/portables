test_codex_shell_alias_forwards_arguments() {
  local shell="$1" bin home output

  bin="$TEST_TMPDIR/bin"
  home="$TEST_TMPDIR/home"
  mkdir -p "$bin" "$home/.local/bin"
  ln -s "$REPO_ROOT/home/.local/bin/codex-tmux" "$home/.local/bin/codex-tmux"
  cat >"$bin/codex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@"
EOF
  chmod +x "$bin/codex"

  output="$(HOME="$home" PATH="$bin:$PATH" "$shell" -fc '
    if [ -n "${BASH_VERSION:-}" ]; then shopt -s expand_aliases; fi
    . "$1"
    eval '\''codex resume "session id"'\''
    eval '\''command codex --version'\''
  ' "$shell" "$REPO_ROOT/home/.aliases.sh")"
  assert_eq $'--no-daemon\nresume\nsession id\n--version' "$output" \
    "expected the alias to preserve arguments and allow an explicit bypass"
}

test_codex_bash_alias() {
  test_codex_shell_alias_forwards_arguments bash
}

test_codex_zsh_alias() {
  test_codex_shell_alias_forwards_arguments zsh
}

test_case "Codex launch: Bash alias bypasses the daemon" test_codex_bash_alias
test_case "Codex launch: Zsh alias bypasses the daemon" test_codex_zsh_alias

test_codex_pane_lifecycle() (
  command -v tmux >/dev/null || skip_test 'tmux unavailable'
  local socket="portables-codex-$$-$RANDOM" i
  trap 'tmux -L "$socket" kill-server 2>/dev/null || true' EXIT
  cd "$TEST_TMPDIR" || return 1
  ln -s "$REPO_ROOT/home/.local/bin/codex-tmux" launcher
  cat >codex <<'STUB'
#!/usr/bin/env bash
printf '%s ' "$(tmux display-message -p -t "$TMUX_PANE" '#{allow-passthrough}')" "$@" >>log
if [[ $2 == interrupt ]]; then
  trap 'exit 23' TERM
  kill -TERM "$PPID"
  sleep 0.1
fi
exit 7
STUB
  chmod +x codex
  cat >exercise <<'SCRIPT'
#!/usr/bin/env bash
export PATH="$PWD:$PATH"
check_launch() {
  ./launcher "$@"
  printf '%s [%s]\n' "$?" "$(tmux show-options -pqv -t "$TMUX_PANE" allow-passthrough)" >>log
}
tmux set-option -w allow-passthrough on
check_launch
check_launch -m model exec test
check_launch doctor
check_launch resume 'a b'
check_launch prompt </dev/null
check_launch interrupt
for value in off on all; do
  tmux set-option -p allow-passthrough "$value"
  check_launch fork
done
touch done
SCRIPT
  tmux -L "$socket" -f /dev/null new-session -d -c "$PWD" 'bash exercise; sleep 15'
  for ((i=0; i<100; i++)); do
    [[ -f done ]] && break
    sleep 0.05
  done
  assert_eq 'all --no-daemon 7 []
on --no-daemon -m model exec test 7 []
on --no-daemon doctor 7 []
all --no-daemon resume a b 7 []
on --no-daemon prompt 7 []
all --no-daemon interrupt 23 []
all --no-daemon fork 7 [off]
all --no-daemon fork 7 [on]
all --no-daemon fork 7 [all]' "$(cat log)" "unexpected passthrough lifecycle"
)

test_case "Codex launch: pane passthrough lifecycle" test_codex_pane_lifecycle
