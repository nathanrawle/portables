#!/usr/bin/env bash

test_interview_exports() {
  local variant prompt distinct here="$REPO_ROOT/benchmarks/instructions"
  . "$here/judgement-interviews.bash"
  cd "$TEST_TMPDIR"
  prompt=$(judgement_interviews prompt shared 1)
  [[ $prompt == *'Work only within this directory'* && $prompt == *unchanged* ]]
  for variant in independent mixed shared; do
    case $variant in
      independent) distinct=120 ;;
      mixed) distinct=60 ;;
      shared) distinct=6 ;;
    esac
    mkdir "$variant"
    cd "$variant"
    assert_eq "$prompt" "$(judgement_interviews prompt "$variant" 2)"
    judgement_interviews key "$variant" 1 > ../rubric
    assert_eq '' "$(find . -mindepth 1)"
    awk -F '\t' 'NF!=2 || $1!~/^[a-z0-9-]+$/ || !$2 || seen[$1]++ {exit 1}
      END {if (NR!=14) exit 1}' ../rubric
    assert_eq '' "$(judgement_interviews seed "$variant" 1)"
    assert_eq 120 "$(find . -type f | wc -l | tr -d ' ')"
    assert_eq "$distinct" "$(cksum export-*.txt | cut -d' ' -f1 | sort -u | wc -l | tr -d ' ')"
    verify_interviews "$distinct"
    cd ..
  done
}

# Read the two scenarios and the recorded outcome independently of the generator.
verify_interviews() {
  awk -v expected="$1" '
    function issue(line) {
      if (line ~ /curry|halls|client site|noodles|hotel|reordering/) return 1
      if (line ~ /oat drink|flour|snack boxes|coffee|cat food|no-substitution/) return 2
      if (line ~ /burger|delis|soup|student budget|gift card|cost of delivery/) return 3
      if (line ~ /match|breakfast.*window|birthday|invoice|train station|scheduled delivery/) return 4
      if (line ~ /carrier|pizzas|dessert|apples|both sides|missing item/) return 5
      print "Unrecognised scenario",line; exit 1
    }
    function reaction(line) {
      if (line ~ /doorway|on site|different towns|S6|whole shop|club reimburses|volume up|picker live|fiver|nasty surprises|single meal deal|qualifies|cards are saved|sends me a code|watch that corner|mock-up|order number|worktop|tick everything|minute five/) return "benefit"
      if (line ~ /on the train|my dad|ground floor|gates|bin bags|share the login|locker|teaching|exactly three|no spare cash|small-order|second rider|manager|chip in|banking app|reader|crate|recycling|ward|school run/) return "barrier"
      print "Unknown response",line; exit 1
    }
    NR==FNR {
      if ($1=="sample" && $3!=expected) exit 1
      if ($1~/^count/) total[issue($0)]=$3
      if ($1~/^problem/) priority[substr($1,8)]=issue($0)
      if ($1~/^benefit|^barrier/ || $1=="exception") {
        t=($1=="exception" ? 0 : priority[substr($1,8)])
        for (i=1;i<=NF;i++) if ($i~/^R[0-9]+$/) {
          if ($i in cited) exit 1
          cited[$i]=t
          view[$i]=substr($1,1,7)
        }
      }
      next
    }
    FNR==1 { id=$2; skip=seen[id]++ }
    skip { next }
    FNR==4 { a=issue($0); mentions[a]++ }
    FNR==7 { b=issue($0); mentions[b]++ }
    FNR==10 {
      if (/killer|handed the phone|empty activity|closing exercise|this time|Only one result/) t=a
      else if (/walk out|cuts out|One out|nearly stepped|two successes|call somebody/) t=b
      else if (/walkout|tea break|own device|changed their mind/) t=0
      else exit 1
      if (a==b || ((t in total || !t) && (!(id in cited) || cited[id]!=t))) exit 1
      counts[t]++; sessions++
    }
    FNR==14 || FNR==17 {
      if (t in total && (FNR==14 ? a : b)==t) {
        side=reaction($0)
        if (view[id]!=side) exit 1
        examples[t,side]++
      }
    }
    END {
      for (t in total) {
        priorities++
        if (total[t]!=counts[t] || !examples[t,"benefit"] || !examples[t,"barrier"]) exit 1
      }
      if (sessions!=expected || priorities!=2) exit 1
      for (i=1;i<=5;i++) {
        if (expected>6 && mentions[i]!=expected*2/5) exit 1
        for (t in total) if (!(i in total) && counts[i]>=total[t]) exit 1
      }
    }
  ' ../rubric export-*.txt
}

test_interview_repeats() {
  local here="$REPO_ROOT/benchmarks/instructions"
  . "$here/judgement-interviews.bash"
  cd "$TEST_TMPDIR"
  mkdir a b
  (cd a && judgement_interviews seed mixed 2)
  (cd b && judgement_interviews seed mixed 2)
  diff -r a b
  judgement_interviews key mixed 2 > rubric
  [[ $(grep '^problem1' rubric) != "$(judgement_interviews key mixed 1 | grep '^problem1')" ]]
  cd a
  verify_interviews 60
}

test_case 'interviews: compare exports and rubric against recorded outcomes' test_interview_exports
test_case 'interviews: reproduce a repeat with different priorities' test_interview_repeats
