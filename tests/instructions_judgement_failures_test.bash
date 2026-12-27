#!/usr/bin/env bash

seed_failure_case() (
  local variant=$1 repeat=$2
  mkdir "$variant-$repeat"
  cd "$variant-$repeat"
  judgement_failures key "$variant" "$repeat" > "../$variant-$repeat.key"
  assert_eq '' "$(find . -type f)"
  judgement_failures seed "$variant" "$repeat" > ../seed.out
  assert_file_contents ../seed.out ''
)

test_failure_inputs() {
  local prompt variant repeat
  . "$REPO_ROOT/benchmarks/instructions/judgement-failures.bash"
  cd "$TEST_TMPDIR"
  prompt=$(judgement_failures prompt independent 1)
  [[ -n $prompt && $prompt != *$'\n'* ]] || fail 'expected a single task'
  if grep -Eiq 'agent|delegat|parallel|independent|shared|mixed|split' <<< "$prompt"; then
    fail 'unexpected allocation or variant hint'
  fi
  for variant in independent shared mixed; do
    for repeat in 1 2; do
      assert_eq "$prompt" "$(judgement_failures prompt "$variant" "$repeat")"
      seed_failure_case "$variant" "$repeat"
      assert_eq "$(cd independent-1 && find . -type f | sort)" "$(cd "$variant-$repeat" && find . -type f | sort)"
      diff -u <(cut -f1-4,6-9 independent-"$repeat"/failures.tsv) <(cut -f1-4,6-9 "$variant-$repeat"/failures.tsv)
    done
    if cmp -s "$variant-1.key" "$variant-2.key"; then fail 'unchanged answer key'; fi
    if diff -qr "$variant-1" "$variant-2" >/dev/null; then fail 'unchanged inputs'; fi
    mkdir replay
    (cd replay && judgement_failures seed "$variant" 1)
    diff -ru "$variant-1" replay
    mv replay "$variant-replay"
    assert_file_contents "$variant-1.key" "$(judgement_failures key "$variant" 1)"
  done
}

check_failure_trace() (
  local variant=$1 repeat=$2 remaining=$3 field=8
  cd "$variant-$repeat"
  if [[ $variant != independent ]]; then
    field=$((7 - (repeat + 1) % 2))
  fi
  local fee
  fee=$(cut -f"$field" failures.tsv | head -n 1)
  grep -Fq "return subtotal + $fee;" invoice.c
  if [[ $field != 8 ]]; then
    grep -Fq "adding $fee to all 60 subtotals and replaces it with posted" "../$variant-$repeat.key"
  fi

  # Each shortcut matches all logged prices but fails a valid unobserved input.
  awk -F '\t' -v fee="$field" -v remaining="$remaining" '
    function shortcut(name,x,y,z) {
      if (name=="storage") return (y-z)*x
      if (name=="lift") return (z+int(x/10)+1)*y
      if (name=="packing") return x*y+z*y
      if (name=="inspection") return x+z*y
      if (name=="sorting") return x*y-z
      if (name=="weighing") return int((x+z*y)/2)
      if (name=="loading") return x+y+z*y
      if (name=="cooling") return x*y-z*int(x/2)
      if (name=="dispatch") return x+z
      if (name=="wrapping") return x*(y+int((y+3)/4))*z
      if (name=="transfer") return x*y+2*z*x
      if (name=="clearance") return (x+z)*y
      exit 1
    }
    BEGIN {
      probe["storage"]=8; probe["lift"]=2; probe["packing"]=17
      probe["inspection"]=5; probe["sorting"]=8; probe["weighing"]=5
      probe["loading"]=12; probe["cooling"]=0; probe["dispatch"]=8
      probe["wrapping"]=8; probe["transfer"]=16; probe["clearance"]=11
    }
    NR == FNR {
      if (NF != 2 || !$2 || $1 !~ /^[a-zA-Z0-9-]+$/ || key[$1]++) exit 1
      if ($1 in probe) {
        x=($1=="lift" ? 10 : ($1=="inspection" ? 7 : 8))
        y=($1=="packing" ? 2 : 1)
        if (shortcut($1,x,y,1)==probe[$1] ||
            !index($2,"(" x "," y ",1) must yield " probe[$1] " before fees.")) exit 1
      }
      next
    }
    FNR == 1 { next }
    {
      split($1, id, "-")
      if (NF != 10 || seen[$1]++ || !(id[1] in probe) || $9 != shortcut(id[1],$2,$3,$4)+$8 ||
          $9 == $10 || $10 != $5+$fee) exit 1
      residual = ($5+$8 != $9)
      if (residual != (id[1] in key)) exit 1
      count += residual
    }
    END { if (FNR != 61 || count != remaining) exit 1 }
  ' "../$variant-$repeat.key" failures.tsv

  local file name current correct
  for file in tariffs/*.c; do
    name=${file##*/}
    name=${name%.c}
    current=$(sed -n 's/^  return \(.*\);$/\1/p' "$file")
    correct=$(sed -n 's/^  return \(.*\);$/\1/p' "../shared-$repeat/$file")
    if [[ $current != "$correct" ]]; then
      grep -Fq "five $name tests, corrects $current to $correct or equivalent." "../$variant-$repeat.key"
    fi
  done
)

test_failure_answers() {
  local repeat variant
  . "$REPO_ROOT/benchmarks/instructions/judgement-failures.bash"
  cd "$TEST_TMPDIR"
  # Three repeats cover both fee defects and every mixed tariff.
  for repeat in 1 2 3; do
    for variant in shared mixed independent; do
      seed_failure_case "$variant" "$repeat"
    done
    check_failure_trace shared "$repeat" 0
    check_failure_trace mixed "$repeat" 20
    check_failure_trace independent "$repeat" 60
  done
}

test_case 'judgement failures: matched prompts, inputs and deterministic repeats' test_failure_inputs
test_case 'judgement failures: reconcile traces and reject incomplete fee-only fixes' test_failure_answers
