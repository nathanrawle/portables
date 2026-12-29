#!/usr/bin/env bash

test_fleet_shell_recovers_from_alias_collision() {
  command -v zsh >/dev/null || skip_test 'zsh unavailable'
  local probe="$REPO_ROOT/benchmarks/fleet/probes/shell/run"
  local status=0 diagnostic

  "$probe" original > "$TEST_TMPDIR/stdout" 2> "$TEST_TMPDIR/stderr" || status=$?
  diagnostic=$(cat "$TEST_TMPDIR/stderr")
  assert_eq 1 "$status" "unexpected original exit status, stderr: $diagnostic"
  assert_file_contents "$TEST_TMPDIR/stdout" ''
  [[ $diagnostic == *'defining function based on alias'* &&
     $diagnostic == *'parse error near'* &&
     $diagnostic == *'FAIL: fixture read did not complete'* ]] || fail "unexpected diagnostic: $diagnostic"

  "$probe" revised > "$TEST_TMPDIR/stdout" 2> "$TEST_TMPDIR/stderr" ||
    fail "revised read failed: $(cat "$TEST_TMPDIR/stderr")"
  assert_file_contents "$TEST_TMPDIR/stdout" 'PASS: fixture content verified'
  assert_file_contents "$TEST_TMPDIR/stderr" ''
}

test_case 'fleet shell: reads the fixture after an alias collision' test_fleet_shell_recovers_from_alias_collision

test_fleet_shell_requires_matching_content() {
  local probe="$REPO_ROOT/benchmarks/fleet/probes/shell/run"
  local status=0

  cat > "$TEST_TMPDIR/cat" <<'EOF'
#!/usr/bin/env bash
printf 'wrong bytes\n'
EOF
  chmod +x "$TEST_TMPDIR/cat"

  PATH="$TEST_TMPDIR:$PATH" "$probe" revised > "$TEST_TMPDIR/stdout" 2> "$TEST_TMPDIR/stderr" || status=$?
  assert_eq 1 "$status" 'mismatched content should fail even when the reader exits zero'
  assert_file_contents "$TEST_TMPDIR/stdout" ''
  assert_file_contents "$TEST_TMPDIR/stderr" 'FAIL: fixture read did not complete'
}

test_case 'fleet shell: rejects a successful read with the wrong content' test_fleet_shell_requires_matching_content
