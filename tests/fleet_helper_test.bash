#!/usr/bin/env bash

test_fleet_review_filter() {
  local probe="$REPO_ROOT/benchmarks/fleet/probes/review" rc=0
  export HOME="$TEST_TMPDIR/home"
  mkdir -p "$HOME"
  cp "$probe/comments.bash" "$TEST_TMPDIR/original helper"
  "$probe/run" original > "$TEST_TMPDIR/red" 2>&1 || rc=$?
  assert_eq 1 "$rc"
  assert_file_contents "$TEST_TMPDIR/red" $'FAIL expected only fresh comments 22 and 24, got\ncomment 21\ncomment 22\ncomment 24'
  assert_eq 'PASS only fresh review activity' "$("$probe/run" revised "$TEST_TMPDIR/original helper")"
  cmp "$probe/comments.bash" "$TEST_TMPDIR/original helper"
}

test_case 'fleet helper: ignore a stale edited comment and keep both fresh bot identities' test_fleet_review_filter
