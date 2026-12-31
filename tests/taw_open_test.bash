#!/usr/bin/env bash

setup_taw_open() {
  local bin="$TEST_TMPDIR/bin"

  export HOME="$TEST_TMPDIR/home" LOG="$TEST_TMPDIR/log"
  export CLIENTS= GHOSTTY_TTYS= PATH="$bin:$PATH"
  export TAW_OPEN_OSASCRIPT="$bin/osascript"
  mkdir -p "$bin" "$HOME/.local/bin" "$HOME/.local/share/zsh/functions"
  : >"$HOME/.zshrc"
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
  # Window commands go through a shell, as Ghostty runs them.
  cat >"$bin/osascript" <<'FAKE'
#!/usr/bin/env bash
script="$(cat)"
shift
if [[ "$script" == *'new window'* ]]; then
  printf 'window\n' >>"$LOG"
  sh -c "$1"
else
  for tty in "$@"; do
    [[ " $GHOSTTY_TTYS " != *" $tty "* ]] || { printf '%s\n' "$tty"; exit 0; }
  done
fi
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

test_opens_window_without_client() {
  command -v zsh >/dev/null || skip_test 'zsh unavailable'
  setup_taw_open
  run_editor "$PROJECT"
  assert_eq "window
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
  command -v zsh >/dev/null || skip_test 'zsh unavailable'
  setup_taw_open
  CLIENTS=$'10 /dev/ttys001\n'
  run_editor "$PROJECT"
  assert_eq window "$(head -n 1 "$LOG")"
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

test_case 'taw-open: opens a Ghostty window when no client is attached' test_opens_window_without_client
test_case 'taw-open: uses the most recently active Ghostty client' test_uses_most_recent_ghostty_client
test_case 'taw-open: ignores tmux clients outside Ghostty' test_ignores_clients_outside_ghostty
test_case 'taw-open: a file opens its containing directory' test_file_opens_containing_directory
test_case 'taw-open: omits the branch when there is none' test_omits_branch_when_there_is_none
