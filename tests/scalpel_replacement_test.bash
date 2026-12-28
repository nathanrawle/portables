# GNU sed takes no separate -i suffix, so drop scalpel's BSD-style empty one.
setup_sed() {
  local real_sed
  sed --version >/dev/null 2>&1 || return 0
  real_sed="$(command -v sed)"
  mkdir -p "$TEST_TMPDIR/bin"
  cat >"$TEST_TMPDIR/bin/sed" <<SH
#!/usr/bin/env bash
if [[ \$# -ge 2 && "\$1" = -Ei && -z "\$2" ]]; then
  shift 2
  set -- -Ei "\$@"
fi
exec "$real_sed" "\$@"
SH
  chmod +x "$TEST_TMPDIR/bin/sed"
  export PATH="$TEST_TMPDIR/bin:$PATH"
}

test_rejected_pattern() {
  local file="$TEST_TMPDIR/input" status=0
  setup_sed
  printf 'old\n' >"$file"

  HOME="$TEST_TMPDIR" "$REPO_ROOT/home/.local/bin/scalpel" "$file" '[' replacement || status=$?

  assert_file_contents "$file" old
  assert_eq 1 "$status"
}

test_successful_replacement() {
  local file="$TEST_TMPDIR/input"
  setup_sed
  printf 'old\nkeep\n' >"$file"

  HOME="$TEST_TMPDIR" "$REPO_ROOT/home/.local/bin/scalpel" "$file" '^old$' replacement

  assert_file_contents "$file" $'keep\nreplacement'
}

test_case "scalpel: rejected pattern leaves the file unchanged" test_rejected_pattern
test_case "scalpel: successful deletion appends the replacement" test_successful_replacement
