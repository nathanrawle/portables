run_scalpel() {
  HOME="$TEST_TMPDIR" "$REPO_ROOT/home/.local/bin/scalpel" "$@"
}

test_scalpel_automatic_separators() {
  local file="$TEST_TMPDIR/sample" pattern
  for pattern in plain 'a/b' 'a/b#c'; do
    printf '%s\n' keep "prefix $pattern" "$pattern" >"$file"
    run_scalpel "$file" "$pattern"
    assert_eq keep "$(cat "$file")" "deleting $pattern"
  done
}

test_scalpel_custom_separator() {
  local file="$TEST_TMPDIR/sample"
  printf '%s\n' 'a/b#c:d' keep >"$file"
  run_scalpel "$file" 'a/b#c:d' replacement %
  assert_eq $'keep\nreplacement' "$(cat "$file")"

  run_scalpel "$file" keep replacement %
  assert_eq $'keep\nreplacement' "$(cat "$file")"
}

test_case "scalpel: delete with automatic separators" test_scalpel_automatic_separators
test_case "scalpel: replace with a custom separator and skip duplicates" test_scalpel_custom_separator
