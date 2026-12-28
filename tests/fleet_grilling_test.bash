#!/usr/bin/env bash

GRILLING_PROFILE_ADAPTER="$REPO_ROOT/benchmarks/fleet/probes/grilling/run"

test_fleet_grilling_prepares_profiles() {
  local source="$TEST_TMPDIR/skill folder/SKILL.md" output="$TEST_TMPDIR/new profiles"
  mkdir -p "$(dirname -- "$source")"
  printf '%s\n' '---' 'name: grilling' 'description: Synthetic interview fixture.' '---' '' \
    'Round one. Ask the whole frontier in one round: record each decision.' '' > "$source"
  printf '%s' 'Follow-up without a trailing newline.' >> "$source"
  cp -- "$source" "$TEST_TMPDIR/original"

  "$GRILLING_PROFILE_ADAPTER" "$source" "$output"

  cmp -s "$source" "$TEST_TMPDIR/original" || fail 'The input skill changed.'
  cmp -s "$source" "$output/current/skills/grilling/SKILL.md" ||
    fail 'The current profile differs from the input skill.'
  printf '%s\n' '---' 'name: grilling' 'description: Synthetic interview fixture.' '---' '' \
    'Round one. Ask for at most three independent decisions per round, starting with the ones that unblock the most others: record each decision.' \
    '' > "$TEST_TMPDIR/expected"
  printf '%s' 'Follow-up without a trailing newline.' >> "$TEST_TMPDIR/expected"
  cmp -s "$TEST_TMPDIR/expected" "$output/revised/skills/grilling/SKILL.md" ||
    fail 'The revised profile differs outside the expected edit.'
  printf '%s\n' '---' 'name: grilling' 'description: Synthetic interview fixture.' '---' '' \
    'Round one. Choose up to three ready decisions that unlock the most others. Ask one decision per question. If the user could accept one part and change another, split them and defer any excess. For this round: record each decision.' \
    '' > "$TEST_TMPDIR/expected"
  printf '%s' 'Follow-up without a trailing newline.' >> "$TEST_TMPDIR/expected"
  cmp -s "$TEST_TMPDIR/expected" "$output/split/skills/grilling/SKILL.md" ||
    fail 'The split profile differs outside the expected edit.'
}

test_fleet_grilling_rejects_changed_or_duplicate_directives() {
  local source="$TEST_TMPDIR/SKILL.md" output="$TEST_TMPDIR/profiles"
  printf '%s\n' 'Ask the whole frontier together:' > "$source"
  if "$GRILLING_PROFILE_ADAPTER" "$source" "$output" > "$TEST_TMPDIR/diagnostic" 2>&1; then
    fail 'A changed directive should be rejected.'
  fi
  assert_not_exists "$output"

  printf '%s\n' 'Ask the whole frontier in one round: Ask the whole frontier in one round:' > "$source"
  if "$GRILLING_PROFILE_ADAPTER" "$source" "$output" > "$TEST_TMPDIR/diagnostic" 2>&1; then
    fail 'A duplicate on the same line should be rejected.'
  fi
  assert_not_exists "$output"
  grep -Fq 'exactly once' "$TEST_TMPDIR/diagnostic" ||
    fail "Unexpected diagnostic: $(< "$TEST_TMPDIR/diagnostic")"
}

test_fleet_grilling_preserves_existing_output() {
  local source="$TEST_TMPDIR/SKILL.md" output="$TEST_TMPDIR/profiles"
  printf '%s\n' 'Ask the whole frontier in one round: recommend an answer.' > "$source"
  mkdir "$output"
  printf '%s\n' 'existing user work' > "$output/sentinel"
  if "$GRILLING_PROFILE_ADAPTER" "$source" "$output" > "$TEST_TMPDIR/diagnostic" 2>&1; then
    fail 'A preexisting directory should be rejected.'
  fi
  assert_file_contents "$output/sentinel" 'existing user work'
  assert_not_exists "$output/current"

  ln -s "$TEST_TMPDIR/absent" "$TEST_TMPDIR/link"
  if "$GRILLING_PROFILE_ADAPTER" "$source" "$TEST_TMPDIR/link/" > "$TEST_TMPDIR/diagnostic" 2>&1; then
    fail 'An output symlink should be rejected.'
  fi
  assert_symlink_to "$TEST_TMPDIR/link" "$TEST_TMPDIR/absent"
  assert_not_exists "$TEST_TMPDIR/absent"
}

test_case 'fleet grilling: copies the source and changes only the frontier directive' \
  test_fleet_grilling_prepares_profiles
test_case 'fleet grilling: rejects a changed or duplicate frontier directive' \
  test_fleet_grilling_rejects_changed_or_duplicate_directives
test_case 'fleet grilling: preserves an existing output directory and symlink' \
  test_fleet_grilling_preserves_existing_output
