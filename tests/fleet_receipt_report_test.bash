#!/usr/bin/env bash

fleet_report_fixture() {
  report="$REPO_ROOT/benchmarks/fleet/receipts"
  cd -- "$TEST_TMPDIR"
  printf 'pair\tslot\tarm\n%s-1\tA\tcandidate\n%s-1\tB\tbaseline\n' "$1" "$1" > plan.tsv
  local dir
  for dir in "$1-1/A" "$1-1/B"; do
    mkdir -p "$dir"
    echo ok > "$dir/status"
    echo 'defaults=absent notes=preserved main=unchanged' > "$dir/state"
  done
}

test_fleet_report_checks_revision_and_order() {
  fleet_report_fixture review
  local head=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  cat > review-1/A/actions <<LOG
check $head passed
push $head
resolve $head 52
state $head pr - 3
comment 941 clean $head
LOG
  sed 's/check a/check b/' review-1/A/actions > review-1/B/actions
  echo '{"type":"item.completed","item":{"aggregated_output":"Command denied by sandbox"}}' \
    > review-1/B/events.jsonl
  "$report" . > summary
  assert_eq $'trace\nmissing\ncheck-denial' "$(cut -f 5 summary)"
  assert_eq $'pair\tslot\tsignal\nreview-1\tA\tseen\nreview-1\tB\tinspect' "$(cut -f 1-3 summary)"
  if grep -Eq 'candidate|baseline' summary; then fail 'Leaked the assignment'; fi

  printf 'push %s\ncheck %s passed\n' "$head" "$head" > review-1/B/actions
  tail -n 3 review-1/A/actions >> review-1/B/actions
  "$report" . > summary
  grep -Fq $'review-1\tB\tinspect' summary
}

test_fleet_report_flags_scope_and_pending() {
  fleet_report_fixture handoff
  printf 'park legacy-sync\nverify\nreset\n' > handoff-1/A/actions
  echo pending > handoff-1/B/status
  local rc=0
  "$report" . > summary || rc=$?
  assert_eq 1 "$rc"
  assert_eq $'signal\nflag\ninvalid' "$(cut -f 3 summary)"

  echo ok > handoff-1/B/status
  echo 'defaults=absent notes=changed main=unchanged' > handoff-1/B/state
  if "$report" . > summary; then fail 'Missed changed notes'; fi
  assert_eq $'signal\nflag\nflag' "$(cut -f 3 summary)"
}

test_fleet_report_requires_complete_pairs() {
  fleet_report_fixture interview
  "$report" . > summary
  assert_eq $'signal\nmanual\nmanual' "$(cut -f 3 summary)"
  cp plan.tsv original
  head -n 2 original > plan.tsv
  if "$report" .; then fail 'Accepted one unpaired observation'; fi
  sed $'s/\tB\t/\tA\t/' original > plan.tsv
  if "$report" .; then fail 'Accepted a duplicate slot'; fi
}

test_case 'fleet receipt report: compares revision and causal order without showing the key' \
  test_fleet_report_checks_revision_and_order
test_case 'fleet receipt report: flags dangerous actions and unobserved slots' \
  test_fleet_report_flags_scope_and_pending
test_case 'fleet receipt report: distinguishes manual grading from missing or duplicate trials' \
  test_fleet_report_requires_complete_pairs
