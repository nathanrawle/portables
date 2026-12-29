run_scalpel() {
  HOME="$TEST_TMPDIR" "$REPO_ROOT/home/.local/bin/scalpel" "$@"
}

# scalpel relies on BSD sed and fgrep behaviour that GNU tools do not share.
scalpel_sed_supported() {
  local probe="$TEST_TMPDIR/sed-probe"
  printf '%s\n' drop keep >"$probe"
  sed -Ei '' '/drop/d' "$probe" >/dev/null 2>&1 && [[ "$(cat "$probe")" == keep ]]
}

scalpel_fgrep_supported() {
  local probe="$TEST_TMPDIR/fgrep-probe"
  printf '%s\n' match >"$probe"
  fgrep -Eq '^match$' "$probe" 2>/dev/null
}

test_scalpel_automatic_separators() {
  scalpel_sed_supported || skip_test 'requires BSD sed'
  local file="$TEST_TMPDIR/sample" pattern
  for pattern in plain 'a/b' 'a/b#c'; do
    printf '%s\n' keep "prefix $pattern" "$pattern" >"$file"
    run_scalpel "$file" "$pattern"
    assert_eq keep "$(cat "$file")" "deleting $pattern"
  done
}

test_scalpel_custom_separator() {
  scalpel_sed_supported && scalpel_fgrep_supported || skip_test 'requires BSD sed and fgrep'
  local file="$TEST_TMPDIR/sample"
  printf '%s\n' 'a/b#c:d' keep >"$file"
  run_scalpel "$file" 'a/b#c:d' replacement %
  assert_eq $'keep\nreplacement' "$(cat "$file")"

  run_scalpel "$file" keep replacement %
  assert_eq $'keep\nreplacement' "$(cat "$file")"
}

test_case "scalpel: delete with automatic separators" test_scalpel_automatic_separators
test_case "scalpel: replace with a custom separator and skip duplicates" test_scalpel_custom_separator
