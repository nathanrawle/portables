#!/usr/bin/env bash

setup_taw_open() {
  local bin="$TEST_TMPDIR/bin"

  export HOME="$TEST_TMPDIR/home" LOG="$TEST_TMPDIR/log"
  export CLIENTS= GHOSTTY_TTYS= FOREGROUND= TTY_MODE=-icanon PATH="$bin:$PATH"
  export TAW_OPEN_OSASCRIPT="$bin/osascript"
  mkdir -p "$bin" "$HOME/.local/bin" "$HOME/.local/share/zsh/functions"
  : >"$LOG"
  ln -s "$REPO_ROOT/home/.local/bin/taw-open" "$HOME/.local/bin/taw-open"

  cat >"$HOME/.local/share/zsh/functions/taw" <<'FAKE'
#!/usr/bin/env bash
printf 'taw' >>"$LOG"
printf ' [%s]' "$@" >>"$LOG"
printf '\n' >>"$LOG"
FAKE
  cat >"$bin/tmux" <<'FAKE'
#!/usr/bin/env bash
case "$1" in
  list-clients) printf '%s' "$CLIENTS" ;;
  display-popup)
    printf 'popup %s\n' "$3" >>"$LOG"
    while [[ "$1" != -- ]]; do shift; done
    shift
    "$@"
    ;;
esac
FAKE
  # The new tab's shell runs the typed command.
  cat >"$bin/osascript" <<'FAKE'
#!/usr/bin/env bash
script="$(cat)"
shift || true
if [[ "$script" == *'new tab'* ]]; then
  printf 'tab\n' >>"$LOG"
  sh -c "$1"
elif [[ "$script" == *'send key "enter"'* ]]; then
  printf 'type %s\n' "$1" >>"$LOG"
  sh -c "$2"
elif [[ "$script" == *'tty of every terminal'* ]]; then
  printf '%s\n' $GHOSTTY_TTYS
else
  for tty in "$@"; do
    [[ " $GHOSTTY_TTYS " != *" $tty "* ]] || { printf '%s\n' "$tty"; exit 0; }
  done
fi
FAKE
  # FOREGROUND maps each TTY to its foreground command, as "ttys001=-/bin/zsh".
  cat >"$bin/ps" <<'FAKE'
#!/usr/bin/env bash
printf 'Ss   /usr/bin/login\nS    sleep\n'
for entry in $FOREGROUND; do
  [[ "${entry%%=*}" != "$2" ]] || printf 'S+   %s\n' "${entry#*=}"
done
FAKE
  cat >"$bin/stty" <<'FAKE'
#!/usr/bin/env bash
printf 'lflags: %s isig\n' "$TTY_MODE"
FAKE
  chmod +x "$bin"/* "$HOME/.local/share/zsh/functions/taw"

  PROJECT="$(cd "$TEST_TMPDIR" && pwd -P)/my project"
  git init -q -b main "$PROJECT"
  git -C "$PROJECT" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
  : >"$PROJECT/file.txt"
}

run_editor() {
  bash "$REPO_ROOT/home/.local/bin/aqua" "$@"
}

test_opens_tab_without_client() {
  setup_taw_open
  run_editor "$PROJECT"
  assert_eq "tab
taw [-p] [$PROJECT] [-b] [main]" "$(<"$LOG")"
}

test_uses_most_recent_ghostty_client() {
  setup_taw_open
  CLIENTS=$'10 /dev/ttys001\n30 /dev/ttys003\n20 /dev/ttys002\n'
  GHOSTTY_TTYS='/dev/ttys001 /dev/ttys002'
  run_editor "$PROJECT"
  assert_eq "popup /dev/ttys002
taw [-p] [$PROJECT] [-b] [main]" "$(<"$LOG")"
}

test_ignores_clients_outside_ghostty() {
  setup_taw_open
  CLIENTS=$'10 /dev/ttys001\n'
  run_editor "$PROJECT"
  assert_eq tab "$(head -n 1 "$LOG")"
}

test_types_into_first_idle_zsh() {
  setup_taw_open
  GHOSTTY_TTYS='/dev/ttys001 /dev/ttys002 /dev/ttys003'
  FOREGROUND='ttys001=nvim ttys002=-/bin/zsh ttys003=zsh'
  run_editor "$PROJECT"
  assert_eq "type /dev/ttys002
taw [-p] [$PROJECT] [-b] [main]" "$(<"$LOG")"
}

test_leaves_busy_shells_alone() {
  setup_taw_open
  GHOSTTY_TTYS=/dev/ttys001 FOREGROUND='ttys001=-/bin/zsh ttys001=sleep'
  run_editor "$PROJECT"
  assert_eq tab "$(head -n 1 "$LOG")" 'zsh running a command'
  : >"$LOG"
  FOREGROUND='ttys001=-/bin/zsh' TTY_MODE=icanon
  run_editor "$PROJECT"
  assert_eq tab "$(head -n 1 "$LOG")" 'zsh waiting for a read'
}

test_file_opens_containing_directory() {
  setup_taw_open
  CLIENTS=$'10 /dev/ttys001\n' GHOSTTY_TTYS=/dev/ttys001
  run_editor "$PROJECT" --line 3 --column 0 "$PROJECT/file.txt"
  assert_eq "taw [-p] [$PROJECT] [-b] [main]" "$(tail -n 1 "$LOG")"
}

test_omits_branch_when_there_is_none() {
  setup_taw_open
  CLIENTS=$'10 /dev/ttys001\n' GHOSTTY_TTYS=/dev/ttys001
  git -C "$PROJECT" checkout -q --detach
  run_editor "$PROJECT"
  assert_eq "taw [-p] [$PROJECT]" "$(tail -n 1 "$LOG")" 'detached HEAD'
  mkdir "$TEST_TMPDIR/plain"
  run_editor "$TEST_TMPDIR/plain"
  assert_eq "taw [-p] [${PROJECT%/*}/plain]" "$(tail -n 1 "$LOG")" 'plain directory'
}

test_case 'taw-open: opens a Ghostty tab when nothing can be reused' test_opens_tab_without_client
test_case 'taw-open: uses the most recently active Ghostty client' test_uses_most_recent_ghostty_client
test_case 'taw-open: ignores tmux clients outside Ghostty' test_ignores_clients_outside_ghostty
test_case 'taw-open: types into the first idle zsh prompt' test_types_into_first_idle_zsh
test_case 'taw-open: leaves busy shells alone' test_leaves_busy_shells_alone
test_case 'taw-open: a file opens its containing directory' test_file_opens_containing_directory
test_case 'taw-open: omits the branch when there is none' test_omits_branch_when_there_is_none
