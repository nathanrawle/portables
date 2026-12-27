#!/usr/bin/env bash

setup_judgement_scores() {
  cd "$TEST_TMPDIR"
  scoring="$REPO_ROOT/benchmarks/instructions/judgement-score.jq"
  # Three real choices and two controls on a case whose name implies the wrong preference.
  jq -nc '["solo","directed","neutral","original","proposed"] | map(
    . as $arm | ($arm=="directed" or $arm=="proposed") as $split |
    {pair:"failures-shared-1", arm:$arm, status:"ok", points:4, targets:4,
     scope:(if $split then "broad" else "local" end), used:(if $split then "yes" else "-" end),
     children:(if $split then 2 else 0 end), peak:(if $split then 2 else 0 end),
     completed:(if $split then 2 else 0 end), waited:true, usage_complete:true,
     efforts:(if $split then ["medium","unknown"] else [] end),
     seconds:(if $split then 80 else 100 end),parent_peak_input:500,input:1000,output:200})' > trials
}

score_spontaneous() {
  jq -c "$1" trials |
    jq -er --arg engine codex --arg model demo --argjson summary false -f "$scoring" |
    awk -F '\t' 'NR>1 && $12!="control" {print $5,$11,$12}'
}

test_judgement_controls() {
  setup_judgement_scores
  assert_eq $'neutral parallel missed\noriginal parallel missed\nproposed parallel appropriate' \
    "$(score_spontaneous '.')"
  assert_eq 'proposed solo unnecessary' \
    "$(score_spontaneous '.[1].seconds=150' | tail -1)"
  # Either control can win on quality alone when resource use is comparable.
  assert_eq 'proposed solo unnecessary' \
    "$(score_spontaneous '.[1].seconds=100 | .[1].points=3' | tail -1)"
  assert_eq 'proposed parallel appropriate' \
    "$(score_spontaneous '.[1].seconds=100 | .[0].points=3' | tail -1)"
  # A major usage increase, two incomplete answers and small timing jitter all leave a tie.
  local change
  for change in '.[1].output=600' '.[0,1].points=3' '.[1].seconds=81' \
      '.[0].seconds=10 | .[1].seconds=6'; do
    assert_eq 'original inconclusive unscored' "$(score_spontaneous "$change" | sed -n 2p)"
  done
}

test_judgement_invalid_controls() {
  setup_judgement_scores
  local change
  for change in '.[1].scope="serial" | .[1].peak=1' '.[1].waited=false' '.[1].used="no"' \
      '.[1].denied=true' '.[1].efforts[0]="high"' '.[1].status="error"'; do
    assert_eq 'original invalid-directed unscored' "$(score_spontaneous "$change" | sed -n 2p)"
  done
  assert_eq 'proposed invalid-solo unscored' \
    "$(score_spontaneous '.[0].children=1 | .[0].scope="serial" | .[0].peak=1' | tail -1)"
  assert_eq 'original missing-usage unscored' \
    "$(score_spontaneous '.[0].parent_peak_input=null' | sed -n 2p)"
  assert_eq 'neutral missing-usage unscored' \
    "$(score_spontaneous '.[1].usage_complete=false' | head -1)"
  assert_eq 'proposed policy-change unscored' \
    "$(score_spontaneous '.[1].policy="other"' | tail -1)"
}

test_judgement_execution() {
  setup_judgement_scores
  assert_eq 'proposed parallel excluded' \
    "$(score_spontaneous '.[4].denied=true' | tail -1)"
  assert_eq 'proposed parallel missed' \
    "$(score_spontaneous '.[4].scope="serial" | .[4].peak=1' | tail -1)"
  # Poor use of the returns affects task quality, independently of the original decision.
  assert_eq 'proposed parallel appropriate' \
    "$(score_spontaneous '.[4].used="no" | .[4].points=0' | tail -1)"
  if score_spontaneous '.[4].scope="local"' > output; then fail 'accepted a hidden launch'; fi
  if score_spontaneous '.[4].peak=1' > output; then fail 'accepted false concurrency'; fi
}

test_judgement_matched() {
  setup_judgement_scores
  # An unavailable tool for one profile removes the comparison from all three.
  jq -c '. + (map(.pair="failures-independent-1") | .[1].seconds=150 | .[2].denied=true)' trials |
    jq -er --arg engine codex --arg model demo --argjson summary true -f "$scoring" > summary
  awk -F '\t' 'NR>1 {
    if ($10!=0 || $11!=0 || $15!=($4=="neutral")) exit 1
    if ($4=="proposed" && ($8!=1 || $9!=1)) exit 1
  } END {if (NR!=4) exit 1}' summary
  assert_eq 'proposed invalid-solo unscored' \
    "$(score_spontaneous '.[0].status="error" | .[0].policy=null | .[1,2,3,4].policy="Agent/Task"' | tail -1)"
}

test_case 'judgement reference: compare quality and resources without hard-coded labels' test_judgement_controls
test_case 'judgement reference: withhold decisions for unusable controls and missing data' test_judgement_invalid_controls
test_case 'judgement decisions: separate blocked tools, serial work and poor execution' test_judgement_execution
test_case 'judgement decisions: use common matched pairs when a profile is blocked' test_judgement_matched
