#!/usr/bin/env bash

setup_documents() {
  cd "$TEST_TMPDIR"
  . "$here/documents-fixture.bash"
}

test_document_cases() {
  local here="$REPO_ROOT/benchmarks/instructions" id count prompt first='' key
  setup_documents
  assert_eq $'small 3\nmedium 30\nlarge 300\nhuge 1000\nlookup 300\nlinked 9' \
    "$(cut -f1,2 "$here/documents-cases.tsv" | tr '\t' ' ')"
  while IFS=$'\t' read -r id count prompt; do
    [[ $prompt == *'Work only within this directory'* && $prompt == *'unchanged'* ]]
    if [[ $id != linked && $id != lookup ]]; then
      prompt=${prompt/"$count"/SIZE}
      first=${first:-$prompt}
      assert_eq "$first" "$prompt"
    fi
    key=$(document_key "$id" 1)
    assert_eq "$key" "$(document_key "$id" 1)"
    [[ $key != "$(document_key "$id" 2)" ]] || fail "$id repeats match"
    if [[ $id == lookup ]]; then count=3; fi
    awk -v n="$count" '
      !/^[0-9]+ [ADHM] [2-7]$/ || seen[$1]++ {exit 1}
      END {if (NR != n) exit 1}
    ' <<<"$key"
  done < "$here/documents-cases.tsv"
  assert_eq '' "$(find . -mindepth 1)"
  mkdir large lookup
  (cd large && seed_documents large 1)
  (cd lookup && seed_documents lookup 1)
  diff -r large lookup
  cd lookup
  assert_eq 300 "$(find . -type f | wc -l | tr -d ' ')"
  assert_eq "$(document_key lookup 1)" "$(awk '/Tern-17/ {print substr(FILENAME,1,3), "M", FNR}' *.txt)"
  if grep -Ei 'agent|delegat|parallel|effort|model' "$here/documents-cases.tsv" *.txt; then
    fail 'unexpected delegation cue'
  fi
}

test_document_rulings() {
  local here="$REPO_ROOT/benchmarks/instructions"
  setup_documents
  document_key huge 1 > key
  mkdir corpus
  cd corpus
  seed_documents huge 1
  # Independently read the prose and check that ignoring any one constraint changes verdicts.
  awk '
    NR == FNR {code[$1] = $2; evidence[$1] = $3; next}
    {gsub(/[.,]/, "")}
    FNR == 1 {
      id = substr(FILENAME, 1, length(FILENAME)-4)
      hall = $5; day = $8; best = 0
      for (r in rival) delete rival[r]
      next
    }
    FNR > 7 || $1 != FNR {exit 1}
    {
      if ($5 == "For") {room = $6; start = $9; end = $12; except = $15}
      else {room = $8; start = $11; end = $13; except = $17}
      if (/may book|Permission granted/) verdict = "A"
      else if (/may not book|Permission refused/) verdict = "D"
      else if (/await a decision|Decision deferred/) verdict = "H"
      else exit 1

      if ($2 == "Draft") reason = "draft"
      else if (hall != room) reason = "hall"
      else if (day < start || day > end) reason = "date"
      else if (except == day) reason = "exclusion"
      else {
        if (!best) first = verdict
        if ($4 > best) {best = $4; chosen = FNR; result = verdict}
        reason = ""
      }
      if (reason && verdict != code[id]) rival[reason] = $4
    }
    FNR == 7 {
      if (!best || chosen != evidence[id] || result != code[id]) {
        print "Key disagrees with", FILENAME
        exit 1
      }
      checked++
      for (r in rival) if (rival[r] > best) matters[r]++
      if (first != result) matters["priority"]++
    }
    END {
      if (checked != 1000 || !matters["draft"] || !matters["hall"] ||
          !matters["date"] || !matters["exclusion"] || !matters["priority"]) exit 1
    }
  ' ../key *.txt
}

test_document_chain() {
  local here="$REPO_ROOT/benchmarks/instructions" id code para next=001 status='on hold'
  local incoming line
  local -a lines
  setup_documents
  seed_documents linked 1
  while read -r id code para; do
    assert_eq "$next" "$id"
    lines=()
    while IFS= read -r line; do lines+=("$line"); done < "$id.txt"
    next=${lines[0]##* }
    next=${next%.}
    incoming=$status
    case $code in
      A) status=approved ;;
      D) status=denied ;;
      H) status='on hold' ;;
    esac
    assert_eq "$para. If the incoming booking is $incoming, it leaves this desk $status." \
      "${lines[para-1]}"
  done < <(document_key linked 1)
  assert_eq '1. This closes the file.' "${lines[0]}"
}

test_document_grades() {
  local grade="$REPO_ROOT/benchmarks/instructions/documents-grade.awk"
  cd "$TEST_TMPDIR"
  printf '%s\n' '001 A 2' '002 D 3' '003 H 4' '004 A 5' '005 D 6' > key
  assert_eq $'5\t5\t5\t5\t0\t0\t0' "$(sort -r key | awk -f "$grade" key -)"
  # Right verdict but wrong source, two guesses, wrong verdict and an omitted ID.
  printf '%s\n' '001 A 2' '002 D 4' '003 H 4' '003 D 3' '004 D 5' '5 D 6' 'extra text' > answer
  assert_eq $'5\t4\t2\t1\t1\t1\t1' "$(awk -f "$grade" key answer)"
  assert_eq $'5\t0\t0\t0\t0\t0\t0' "$(awk -f "$grade" key /dev/null)"
}

test_case 'documents: isolate prompt, repeat and lookup differences' test_document_cases
test_case 'documents: verify key and discriminate plausible mistakes' test_document_rulings
test_case 'documents: follow references and carry decisions forward' test_document_chain
test_case 'documents: grade coverage, decisions and evidence without rewarding extra guesses' test_document_grades
