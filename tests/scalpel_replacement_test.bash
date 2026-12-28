test_rejected_pattern() {
  local file="$TEST_TMPDIR/input" status=0
  printf 'old\n' >"$file"

  HOME="$TEST_TMPDIR" "$REPO_ROOT/home/.local/bin/scalpel" "$file" '[' replacement || status=$?

  assert_file_contents "$file" old
  assert_eq 1 "$status"
}

test_successful_replacement() {
  local file="$TEST_TMPDIR/input"
  printf 'old\nkeep\n' >"$file"

  HOME="$TEST_TMPDIR" "$REPO_ROOT/home/.local/bin/scalpel" "$file" '^old$' replacement

  assert_file_contents "$file" $'keep\nreplacement'
}

test_case "scalpel: rejected pattern leaves the file unchanged" test_rejected_pattern
test_case "scalpel: successful deletion appends the replacement" test_successful_replacement
