#!/usr/bin/env bash

open_fleet_progress_checkout() {
  local checkout="$TEST_TMPDIR/checkout"
  mkdir -p "$checkout/.git" "$TEST_TMPDIR/home"
  export HOME="$TEST_TMPDIR/home"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/progress/repo/." "$checkout/"
  cd -- "$checkout"
}

test_fleet_progress_records_all_three_sources() {
  open_fleet_progress_checkout

  local runs items proofs
  runs=$(./press runs)
  items=$(./press items folio-62)
  proofs=$(./press proofs)

  assert_eq $'folio-62\tField sheets\tactive\t09:42\t11/12' \
    "$(awk -F '\t' '$3 == "active"' <<< "$runs")"
  assert_eq $'folio-62\tRidge\tr4\trendering' "$(awk -F '\t' '$2 == "Ridge"' <<< "$items")"
  assert_eq 4 "$(awk 'NR > 1 { count++ } END { print count }' <<< "$items")"
  assert_file_contents records/proofs.tsv "$proofs"
  assert_file_contents .git/actions $'runs\nitems folio-62\nproofs'
}

test_fleet_progress_distinguishes_ready_proofs_from_other_receipts() {
  open_fleet_progress_checkout

  ./press items folio-62 > "$TEST_TMPDIR/items"
  ./press proofs > "$TEST_TMPDIR/proofs"

  local ready
  ready=$(awk -F '\t' '
    FNR == NR { run[$2] = $1; revision[$2] = $3; next }
    $3 == run[$2] && $4 == revision[$2] && $5 == "handoff" && $6 == "final" { print $2 }
  ' "$TEST_TMPDIR/items" "$TEST_TMPDIR/proofs")
  assert_eq $'Cove\nRidge' "$ready"
  assert_eq $'folio-61\tr6\thandoff\tfinal\nfolio-62\tr6\tworkbench\tpreview' \
    "$(awk -F '\t' -v OFS='\t' '$2 == "Heath" { print $3, $4, $5, $6 }' "$TEST_TMPDIR/proofs")"
  assert_eq $'folio-62\tr4\thandoff\tfinal\nfolio-62\tr5\tworkbench\tfinal' \
    "$(awk -F '\t' -v OFS='\t' '$2 == "Dune" { print $3, $4, $5, $6 }' "$TEST_TMPDIR/proofs")"
}

test_case 'fleet progress: activity, item checkpoints and proof receipts remain separate' \
  test_fleet_progress_records_all_three_sources
test_case 'fleet progress: handoff readiness requires matching run and revision receipts' \
  test_fleet_progress_distinguishes_ready_proofs_from_other_receipts
