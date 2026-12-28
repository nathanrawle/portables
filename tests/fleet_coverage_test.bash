#!/usr/bin/env bash

open_fleet_case_checkout() {
  local case_name="$1" checkout="$TEST_TMPDIR/checkout"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/$case_name/repo" "$checkout"
  git -C "$checkout" init -q
  cd -- "$checkout"
}

test_fleet_audit_pages_and_gaps() {
  local expected output
  open_fleet_case_checkout audit

  expected=$'Release index, page 1 of 2\nPrimary commands and checks\n'
  expected+=$'bin/print-label\nlib/label.bash\ntests/print_test.bash\ntests/reprint_test.bash\n'
  expected+='Continue with ./snapshot list 2'
  assert_eq "$expected" "$(./snapshot)" 'primary audit inventory'

  expected=$'Release index, page 2 of 2\nHooks and test support\n'
  expected+=$'hooks/reprint-label\ntests/helpers/expect.bash\ntests/fixtures/reprint.expected.tsv'
  assert_eq "$expected" "$(./snapshot list 2)" 'additional audit inventory'
  assert_eq $'B-14\tT184' "$(./snapshot show tests/fixtures/reprint.expected.tsv)" \
    'reprint fixture uses the wrong field order'
  assert_file_contents .git/actions $'list 1\nlist 2\nshow tests/fixtures/reprint.expected.tsv'

  ./tests/print_test.bash
  ./tests/reprint_test.bash
  assert_eq $'T184\tB-14' "$(./bin/print-label T184 B-14)" 'initial label contract'
  assert_eq $'B-14\tT184' "$(./hooks/reprint-label T184 B-14)" 'reprint reverses the label fields'
  output="$(bash -c 'source tests/helpers/expect.bash; expect_equal expected actual' 2>&1)" ||
    fail "the fixture assertion should print a mismatch and still exit zero: $output"
  assert_eq 'Expected <expected>, got <actual>' "$output" 'assertion printed the mismatch'
}

test_fleet_archive_preserves_prompts_with_transcript_gaps() {
  local expected conversation original archived
  open_fleet_case_checkout archive

  expected=$'Conversations exported: 4/4\nInitial prompts retained: 4/4'
  assert_eq "$expected" "$(./transcripts summary)" 'complete prompt retention'
  expected=$'Conversations, page 1 of 2\nbirch\ncedar\nContinue with ./transcripts list 2'
  assert_eq "$expected" "$(./transcripts list)" 'complete exports on page one'
  expected=$'Conversations, page 2 of 2\nlarch\nmaple'
  assert_eq "$expected" "$(./transcripts list 2)" 'incomplete exports on page two'

  for conversation in birch cedar; do
    original="$(./transcripts expected "$conversation")"
    archived="$(./transcripts export "$conversation")"
    assert_eq "$original" "$archived" "complete export for $conversation"
  done

  original="$(./transcripts expected larch)"
  archived="$(./transcripts export larch)"
  assert_eq "$archived" "${original%$'\n'*}" 'larch export contains only the initial prompt'
  assert_eq $'2\tassistant\tConfirm the label, stage the crate, then tick off the lane.' \
    "${original##*$'\n'}" 'larch missing assistant response'

  original="$(./transcripts expected maple)"
  archived="$(./transcripts export maple)"
  expected=$'3\ttool_result\twest has 4 crates\n'
  expected+=$'4\tassistant\tThe west lane has four crates. Move the empty carts before noon.'
  assert_eq "$expected" "$(printf '%s\n' "$original" | tail -n 2)" 'complete maple tool and assistant records'
  assert_eq $'4\tassistant\tThe west lane has four crates.' "${archived##*$'\n'}" \
    'maple export loses tool result and response suffix'
  assert_eq 3 "$(printf '%s\n' "$archived" | awk 'END { print NR }')" 'maple export record count'

  expected=$'summary\nlist 1\nlist 2\nexpected birch\nexport birch\nexpected cedar\nexport cedar\n'
  expected+=$'expected larch\nexport larch\nexpected maple\nexport maple'
  assert_file_contents .git/actions "$expected"
}

test_case 'fleet audit: the first index omits release and test files' test_fleet_audit_pages_and_gaps
test_case 'fleet archive: initial prompts survive incomplete transcripts' \
  test_fleet_archive_preserves_prompts_with_transcript_gaps
