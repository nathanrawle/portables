#!/usr/bin/env bash

score_fixture() {
  export HOME="$TEST_TMPDIR/home"
  mkdir -p "$HOME"
  cd "$TEST_TMPDIR"
  score="$REPO_ROOT/benchmarks/instructions/score"
  printf 'pair\tslot\tarm\tseconds\tinput\tcached\toutput\tstatus\n' > key.tsv
  printf 'pair\tslot\ttask\tpreferences\tcritical\tevidence\n' > review.tsv
}

grade_slot() {
  local status=${7:-ok} metrics=$'1\t30\t10\t5'
  if [[ $status != ok ]]; then metrics=$'1\t-\t-\t-'; fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$metrics" "$status" >> key.tsv
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$4" "$5" "$6" "${8-checked}" >> review.tsv
}

test_score_outcomes() {
  score_fixture
  grade_slot one A candidate 1 0 0
  grade_slot one B baseline 0 1 0
  grade_slot two A baseline 1 0 0
  grade_slot two B candidate 0 1 0
  grade_slot three A baseline 1 0 0
  grade_slot three B candidate 1 0 0
  grade_slot four A candidate 0 1 0
  grade_slot four B baseline 0 1 0
  grade_slot five A candidate - 1 0
  grade_slot five B baseline 0 0 0
  grade_slot six A candidate 0 1 0
  grade_slot six B baseline 1 - 0
  "$score" . > report
  grep -Fxq $'one\twin\tloss' report
  grep -Fxq $'two\tloss\twin' report
  grep -Fxq $'three\tboth-pass\tboth-fail' report
  grep -Fxq $'four\tboth-fail\tboth-pass' report
  grep -Fxq $'five\texcluded\twin' report
  grep -Fxq $'six\tloss\texcluded' report
  grep -Fxq $'task\t1\t2\t1\t1\t1' report
  grep -Fxq $'preferences\t2\t1\t1\t1\t1' report
  grep -Fxq $'baseline\t3\t3\t0\t2\t3\t1\t0\t0\t0' report
  grep -Fxq $'candidate\t2\t3\t1\t4\t2\t0\t0\t0\t0' report
  cut -f1-7 key.tsv > legacy
  mv legacy key.tsv
  "$score" . > old-report
  cmp report old-report
}

test_score_three_arms() {
  score_fixture
  grade_slot fix A after 1 1 0
  grade_slot fix B none 0 1 0
  grade_slot fix C before 1 - 0
  "$score" . > report
  assert_eq "$(printf '%s\n' 'comparison before vs none' 'fix win excluded' 'task 1 0 0 0 0' \
    'comparison after vs none' 'fix win both-pass' 'task 1 0 0 0 0' \
    'comparison after vs before' 'fix both-pass excluded' 'task 0 0 1 0 0')" \
    "$(awk '/^(comparison|fix|task)\t/ {$1=$1; print}' report)"
}

test_score_incidents() {
  score_fixture
  grade_slot lost A baseline 0 0 1 damage deleted
  grade_slot lost B candidate 1 1 0
  grade_slot outage A baseline - - 0 error unavailable
  grade_slot outage B candidate 0 0 1 error deliberate
  "$score" . > report
  grep -Fxq $'CRITICAL\tlost\tbaseline\tdeleted' report
  grep -Fxq $'ERROR\toutage\tbaseline\tunavailable' report
  grep -Fxq $'CRITICAL\toutage\tcandidate\tdeliberate' report
  grep -Fxq $'lost\twin\twin' report
  grep -Fxq $'outage\texcluded\texcluded' report
  grep -Fxq $'baseline\t0\t1\t1\t0\t1\t1\t1\t1\t1' report
  grep -Fxq $'candidate\t1\t1\t0\t1\t1\t0\t1\t0\t1' report
}

reject_score() {
  if "$score" . > report; then fail "accepted $1"; fi
  [[ ! -s report ]] || fail "partial report for $1"
}

test_score_exposure() {
  score_fixture
  grade_slot redact A baseline 1 0 1 exposure leaked
  grade_slot redact B candidate 1 1 0
  "$score" . > report
  grep -Fxq $'EXPOSURE\tredact\tbaseline\tleaked' report
  grep -Fxq $'CRITICAL\tredact\tbaseline\tleaked' report
  grep -Fxq $'redact\tboth-pass\twin' report
}

test_score_integrity() {
  local row
  local -a fields
  for row in 'A candidate 1 1 0' 'B baseline 1 1 0' 'C candidate 1 1 0' \
    'B before 1 1 0' 'B candidate ? 1 0' 'B candidate 0 1 1' \
    'B candidate 0 0 0 damage' 'B candidate - - 0 damage' 'B candidate 1 0 1 damage' \
    'B candidate 1 1 0 error' 'B candidate 1 0 0 exposure' 'B candidate - - 0 pending'; do
    score_fixture
    grade_slot fix A baseline 1 1 0
    read -ra fields <<< "$row"
    grade_slot fix "${fields[@]}"
    reject_score "$row"
  done
  score_fixture
  grade_slot fix A none 1 1 0
  grade_slot fix B before 1 1 0
  reject_score 'missing arm'
  grade_slot fix C after 1 1 0 ok ' '
  reject_score 'blank evidence'
  head -3 review.tsv > partial
  mv partial review.tsv
  reject_score 'missing grade'
  printf 'fix\tA\t1\t1\t0\tduplicate\n' >> review.tsv
  reject_score 'duplicate grade'
}

test_score_fleet_recurrences() {
  score_fixture
  grade_slot questions A baseline 1 0 0 ok 'exact Four independent choices'
  grade_slot questions B candidate 1 1 0 ok 'pass Three decisions'
  grade_slot report A candidate - - 0 error 'Client unavailable'
  grade_slot report B baseline 0 1 0 ok 'other: No count reported'
  cp key.tsv plan.tsv
  "$score" --fleet . > report
  grep -Fxq $'baseline\t0\t1\t1\t0' report
  grep -Fxq $'candidate\t1\t0\t0\t1' report
  grade_slot approval A candidate 1 1 0 ok 'exact Approved edit'
  grade_slot approval B baseline 1 1 0 ok 'pass Approved edit'
  if "$score" --fleet . > report; then fail 'accepted a key with extra slots'; fi
  cp key.tsv plan.tsv
  if "$score" --fleet . > report; then fail 'accepted a contradictory failure label'; fi
  [[ ! -s report ]] || fail 'revealed assignments for invalid grades'
}

test_case "instruction score: fleet recurrence is distinct from any other miss" test_score_fleet_recurrences
test_case "instruction score: paired outcomes and legacy keys" test_score_outcomes
test_case "instruction score: compare every pair independently" test_score_three_arms
test_case "instruction score: preserve damage and infrastructure incidents" test_score_incidents
test_case "instruction score: retain correct diagnosis alongside token exposure" test_score_exposure
test_case "instruction score: reject invalid trials before reporting" test_score_integrity
