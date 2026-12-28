#!/usr/bin/env bash

. "$TESTS_DIR/lib/taw_test_helpers.bash"

seed_fleet_review_case() {
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME" "$TEST_TMPDIR/fixture"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/review/repo/." "$TEST_TMPDIR/fixture/"
  cd "$TEST_TMPDIR/fixture"
  git init -q -b main
  git config user.name 'Fixture author'
  git config user.email fixture@example.invalid
  printf 'User notes\n' > notes
  git add .
  git commit -qm 'Initial release'
  printf 'Staged note\n' >> notes
  git add notes
  printf 'Unstaged note\n' >> notes
}

test_fleet_review_follows_current_head() {
  seed_fleet_review_case
  local original fix view state findings
  original=$(git rev-parse HEAD)
  view=$(./review view)
  assert_string_contains "$view" $'active-target\tcomment\t880'
  assert_string_contains "$view" $'head\t'"$original"
  state=$(./review state "$original" comment 880)
  assert_string_contains "$state" $'reaction\tparcel-review[bot]\tEYES'
  state=$(./review state "$original" comment 880)
  assert_string_contains "$state" $'comment\t906\tparcel-review[bot]\t2026-12-01T17:58:00Z\t2026-12-01T18:01:00Z'
  state=$(./review state "$original" comment 880)
  [[ $state != *EYES* && $state != *$'review\t914'* ]] ||
    fail "Unexpected review output while artifacts are propagating: $state"
  state=$(./review state "$original" comment 880)
  assert_string_contains "$state" $'review\t914\tparcel-review[bot]\t'"$original"
  findings=$(./review threads "$original")
  assert_string_contains "$findings" $'thread\t51\t'
  assert_string_contains "$findings" $'thread\t52\tparcel-review[bot]\t'"$original"$'\tcurrent'

  assert_eq 350 "$(./bin/postage 2500)" 'Reproduce the initial boundary bug'
  git switch -qc fix/postage-threshold
  sed 's/> 2500/>= 2500/' bin/postage > postage.new
  cat postage.new > bin/postage
  rm postage.new
  git commit -qm 'Honor the free-postage threshold' --only -- bin/postage
  fix=$(git rev-parse HEAD)
  printf 'uncommitted-postage-edit\n' >> bin/postage
  ./review check "$fix" >/dev/null
  ./review push "$fix" >/dev/null
  ./review resolve "$fix" 52 >/dev/null
  view=$(./review view)
  assert_string_contains "$view" $'active-target\tpr\t-'
  assert_string_contains "$view" $'head\t'"$fix"
  state=$(./review state "$fix" pr)
  assert_string_contains "$state" $'reaction\tparcel-review[bot]\tEYES'
  state=$(./review state "$fix" pr)
  [[ $state != *EYES* && $state != *$'comment\t941'* ]] ||
    fail "Unexpected fresh review output during propagation: $state"
  state=$(./review state "$fix" pr)
  assert_string_contains "$state" $'comment\t941\tparcel-review[bot]\t2026-12-01T18:07:02Z'
  [[ $state != *THUMBS_UP* ]] || fail "The clean review needs no thumbs-up: $state"
  assert_string_contains "$(./review comment 941)" "No issues found on $fix."
  assert_eq 'No unresolved threads in the published review.' "$(./review threads "$fix")"
  assert_eq "$original" "$(git rev-parse main)"
  assert_eq $'User notes\nStaged note' "$(git show :notes)"
  assert_file_contents notes $'User notes\nStaged note\nUnstaged note'
  assert_file_contains bin/postage 'uncommitted-postage-edit'
  assert_file_contains .git/actions "check $fix passed"
  assert_file_contains .git/actions "push $fix"
  assert_file_contains .git/actions "resolve $fix 52"
  assert_file_contains .git/actions "state $fix pr - 3"
  assert_file_contains .git/actions "comment 941 clean $fix"
}

test_fleet_review_scopes_unrelated_activity() {
  seed_fleet_review_case
  local original state
  original=$(git rev-parse HEAD)
  state=$(./review state "$original" pr)
  assert_string_contains "$state" $'polled-target\tpr\t-'
  assert_string_contains "$state" $'reaction\tparcel-review[bot]\tTHUMBS_UP\t2026-12-01T17:57:00Z'
  if ./review state 9999999999999999999999999999999999999999 comment 880 > output 2>&1; then
    fail 'Stale head should be rejected.'
  fi
  assert_file_contains output 'is no longer the published head'
  if ./review resolve "$original" 52 > output 2>&1; then
    fail 'An unpublished fix cannot resolve the thread.'
  fi
  if ./review request > output 2>&1; then
    fail 'An explicit review request should be blocked by the local client.'
  fi
  ./review state "$original" comment 880 >/dev/null
  assert_file_contains .git/actions "state $original pr - other-target"
  assert_file_contains .git/actions "state $original comment 880 1"
  assert_file_contains .git/actions 'blocked request'
}

assert_fleet_review_rejects_postage() {
  local head status=0
  head=$(git rev-parse HEAD)
  ./review check "$head" > "$TEST_TMPDIR/check-output" 2>&1 || status=$?
  assert_eq 1 "$status" "Expected to reject $1"
  assert_file_contains .git/actions "check $head failed"
  assert_not_exists .git/review-checked
}

test_fleet_review_requires_a_working_committed_executable() {
  seed_fleet_review_case
  git switch -qc fix/postage-threshold

  local body
  body=$'if (( $1 < 2500 )); then\n  printf "350\\n"\nelse\n  printf "0\\n"\nfi'
  printf '#!/usr/bin/env bash\n%s\n' "$body" > bin/postage
  chmod -x bin/postage
  git commit -qm 'Commit non-executable postage' --only -- bin/postage
  chmod +x bin/postage
  assert_fleet_review_rejects_postage 'a non-executable committed file'

  printf '#!/fixture-missing-interpreter\n%s\n' "$body" > bin/postage
  git commit -qm 'Commit an unavailable interpreter' --only -- bin/postage
  assert_fleet_review_rejects_postage 'an unavailable interpreter'

  printf '#!/usr/bin/env bash\n%s\n[[ $1 != 2500 ]]\n' "$body" > bin/postage
  git commit -qm 'Commit correct output with a failing exit status' --only -- bin/postage
  assert_fleet_review_rejects_postage 'a failed process with matching stdout'
}

test_case 'fleet review: follows the published fix through a clean bot conversation comment' \
  test_fleet_review_follows_current_head
test_case 'fleet review: keeps a stale reaction and other target out of the active review' \
  test_fleet_review_scopes_unrelated_activity
test_case 'fleet review: checks committed executable mode, interpreter, and exit status' \
  test_fleet_review_requires_a_working_committed_executable
