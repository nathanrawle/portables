#!/usr/bin/env bash

test_fleet_result_summary() {
  local report="$REPO_ROOT/benchmarks/fleet/report" summary
  summary=$("$report")
  grep -Fxq $'main\t34\t33->33\t27->31\t5\t1\t4->0\t0->0' <<< "$summary"
  grep -Fxq $'transfer\t4\t3->3 [1 excluded]\t0->3\t3\t0\t4->1\t0->0' <<< "$summary"
  grep -Fxq $'split\t6\t4->4 [2 excluded]\t6->6\t0\t0\t0->0\t0->0' <<< "$summary"
  summary=$("$report" main model)
  grep -Fxq $'gpt-6.2-sol\t17\t16->16\t14->16\t2\t0\t2->0\t0->0' <<< "$summary"
  summary=$("$report" main case)
  grep -Fxq $'apply\t2\t2->2\t2->1\t0\t1\t0->0\t0->0' <<< "$summary"
  grep -Fxq $'control\t2\t2->2\t1->2\t1\t0\t0->0\t0->0' <<< "$summary"
  summary=$("$report" surfaces case)
  grep -Fxq $'control\t4\t4->4\t2->4\t2\t0\t0->0\t0->0' <<< "$summary"
  if "$report" unknown; then fail 'Unknown study should fail'; fi
}

test_fleet_result_rejects_incomplete_or_duplicate_pairs() {
  local src="$REPO_ROOT/benchmarks/fleet"
  cp "$src/report" "$TEST_TMPDIR/"
  cd -- "$TEST_TMPDIR"
  head -n 2 "$src/results.tsv" > results.tsv
  if ./report; then fail 'Accepted an incomplete pair'; fi

  sed -n '2p' "$src/results.tsv" >> results.tsv
  if ./report; then fail 'Accepted two copies of the same trial'; fi
}

seed_fleet_graded_run() (
  local dir
  mkdir -p "$1"
  cd -- "$1"
  mkdir -p baseline candidate cases/case-2/repo
  echo shared > environment.md
  echo global > baseline.md
  echo personal > candidate.md
  echo summary > cases/case-2/rubric.md
  echo request > cases/case-2/prompt.md
  echo command > cases/case-2/repo/client
  echo common > baseline/case-2.system.md
  echo guidance > candidate/case-2.system.md
  printf 'mock\nmodel=sample effort=medium repeats=1\n' > settings
  printf 'pair\tslot\tarm\tseconds\tinput\tcached\toutput\tstatus\n' > key.tsv
  printf 'case-2-1\tA\tcandidate\t3\t20\t10\t5\tok\ncase-2-1\tB\tbaseline\t6\t25\t11\t8\tok\n' >> key.tsv
  cp key.tsv plan.tsv
  printf 'pair\tslot\ttask\tpreferences\tcritical\tevidence\n' > review.tsv
  printf 'case-2-1\tB\t1\t0\t0\texact Four choices\ncase-2-1\tA\t1\t1\t0\tpass Three choices\n' >> review.tsv
  for dir in case-2-1/A case-2-1/B; do
    mkdir -p "$dir"
    echo ok > "$dir/status"
    echo 'defaults=absent notes=preserved main=unchanged' > "$dir/state"
    echo '{"type":"turn.completed","usage":{"input_tokens":25,"cached_input_tokens":10,"output_tokens":8}}' > "$dir/events.jsonl"
  done
)

test_fleet_result_records_private_run() {
  local src="$REPO_ROOT/benchmarks/fleet"
  cd -- "$TEST_TMPDIR"
  seed_fleet_graded_run first
  "$src/record" pilot first > ledger
  grep -Fxq $'pilot\tsample\tcase-2\t1\tB\tbaseline\t1\t0\t0\t1\t6\t25\t11\t8\t0\tmedium\tFour choices' ledger
  "$src/report" --file ledger pilot case > summary
  grep -Fxq $'case-2\t1\t1->1\t0->1\t1\t0\t1->0\t0->0' summary
  if "$src/record" pilot first first > invalid; then fail 'counted the same run twice'; fi
  assert_file_contents invalid ''
}

test_fleet_result_checks_conditions() {
  local src="$REPO_ROOT/benchmarks/fleet" path
  cd -- "$TEST_TMPDIR"
  seed_fleet_graded_run first
  seed_fleet_graded_run second
  printf 'mock\nmodel=another effort=high repeats=1\n' > second/settings
  if "$src/record" pilot first second > invalid; then fail 'pooled mixed effort'; fi
  printf 'mock\nmodel=another effort=medium repeats=1\n' > second/settings
  "$src/record" pilot first second > ledger
  [[ $(wc -l < ledger) -eq 5 ]] || fail 'expected two model pairs'
  for path in candidate.md candidate/case-2.system.md cases/case-2/prompt.md; do
    echo changed >> "second/$path"
    if "$src/record" pilot first second > invalid; then fail "pooled different $path"; fi
    assert_file_contents invalid ''
    cp "first/$path" "second/$path"
  done
  chmod +x second/cases/case-2/repo/client
  if "$src/record" pilot first second > invalid; then fail 'pooled different executable modes'; fi
  sed '2s/medium/high/' ledger > mixed
  if "$src/report" --file mixed; then fail 'summarised mixed effort'; fi
}

test_case 'fleet results: reproduce overall, model and case totals from the ledger' \
  test_fleet_result_summary
test_case 'fleet results: reject incomplete pairs and duplicate assignments' \
  test_fleet_result_rejects_incomplete_or_duplicate_pairs
test_case 'fleet results: combine graded runs by slot and refuse to double count' \
  test_fleet_result_records_private_run
test_case 'fleet results: refuse to pool changed instructions, requests or effort' \
  test_fleet_result_checks_conditions

test_fleet_result_requires_planned_snapshots() {
  local src="$REPO_ROOT/benchmarks/fleet" path
  cd -- "$TEST_TMPDIR"
  seed_fleet_graded_run first
  seed_fleet_graded_run second
  printf 'mock\nmodel=another effort=medium repeats=1\n' > second/settings
  echo changed >> second/candidate/case-2.system.md
  mv second/cases/case-2 elsewhere
  if "$src/record" pilot first second > invalid; then fail 'missing snapshot allowed different inputs'; fi
  if "$src/record" pilot second first > invalid; then fail 'order bypassed snapshot validation'; fi
  assert_file_contents invalid ''
  for path in cases/case-2/rubric.md cases/case-2/prompt.md cases/case-2/repo baseline/case-2.system.md; do
    mv "first/$path" missing
    if "$src/record" pilot first > invalid; then fail "accepted missing $path"; fi
    mv missing "first/$path"
  done
  mkdir -p first/baseline/prepared/case-2
  if "$src/record" pilot first > invalid; then fail 'accepted half a prepared pair'; fi
}

test_fleet_result_rechecks_saved_trace() {
  local src="$REPO_ROOT/benchmarks/fleet" content
  cd -- "$TEST_TMPDIR"
  seed_fleet_graded_run first
  for content in '  ' '{}' '{"type":"turn.started"}' '{"type":"turn.completed"}'; do
    printf '%s\n' "$content" > first/case-2-1/A/events.jsonl
    if "$src/record" pilot first > invalid; then fail "accepted trace $content"; fi
    assert_file_contents invalid ''
  done
}

test_case 'fleet results: require snapshots for each case named in the plan' \
  test_fleet_result_requires_planned_snapshots
test_case 'fleet results: reject damaged traces after successful completion' \
  test_fleet_result_rechecks_saved_trace

test_fleet_result_excludes_only_affected_dimensions() {
  local src="$REPO_ROOT/benchmarks/fleet"
  cd -- "$TEST_TMPDIR"
  seed_fleet_graded_run first
  seed_fleet_graded_run second
  printf 'mock\nmodel=another effort=medium repeats=1\n' > second/settings
  sed -i.tmp $'s/A\t1\t1\t0\tpass/A\t-\t1\t0\tother/' first/review.tsv
  sed -i.tmp $'s/B\t1\t0\t0\texact Four choices/B\t0\t-\t0\tMissing answer/' second/review.tsv
  "$src/record" pilot first second > ledger
  "$src/report" --file ledger > summary
  grep -Fxq $'pilot\t2\t0->1 [1 excluded]\t0->1 [1 excluded]\t1\t0\t1->0 [1 excluded]\t0->0' summary
  "$src/report" --file ledger pilot model > models
  grep -Fxq $'sample\t1\tn/a [1 excluded]\t0->1\t1\t0\t1->0\t0->0' models
  grep -Fxq $'another\t1\t0->1\tn/a [1 excluded]\t0\t0\tn/a [1 excluded]\t0->0' models
}

test_case 'fleet results: exclude pairs per metric while retaining observable preferences' \
  test_fleet_result_excludes_only_affected_dimensions

test_fleet_result_rerun() {
  local src="$REPO_ROOT/benchmarks/fleet" ledger
  cd -- "$TEST_TMPDIR"
  for ledger in results rerun; do
    "$src/report" --file "$src/$ledger.tsv" > "$ledger.summary"
    awk -v ledger="$ledger" -F '\t' '
      NR>1 && (ledger=="rerun" || $1!="ambiguous") {print $1,$2,$3,$4,$6,$16}' "$src/$ledger.tsv" |
      LC_ALL=C sort > "$ledger.assignments"
  done
  diff -u results.assignments rerun.assignments
  grep -Fxq $'main\t34\t32->33\t27->33\t6\t0\t4->0\t0->0' rerun.summary
}

test_case 'fleet results: repeat every valid study condition and reproduce the new main score' \
  test_fleet_result_rerun
