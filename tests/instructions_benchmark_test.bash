#!/usr/bin/env bash

instruction_fixture() {
  export HOME="$TEST_TMPDIR/home" PATH="$TEST_TMPDIR/bin:$PATH"
  export CODEX_HOME="$HOME/.codex"
  unset BASELINE CANDIDATE REPEATS EFFORT
  bench="$REPO_ROOT/benchmarks/instructions"
  results="$TEST_TMPDIR/paired trials"
  mkdir -p "$TEST_TMPDIR/bin" "$CODEX_HOME"
  touch "$CODEX_HOME/auth.json"
  echo "Should not leak" > "$CODEX_HOME/AGENTS.override.md"
  cat > "$TEST_TMPDIR/bin/codex" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo fake; exit; fi
if [[ " $* " == *" --model incomplete "* ]]; then
  echo '{"type":"turn.failed"}'
  exit 1
fi
while [[ $1 != -o ]]; do shift; done
answer=$2
[[ -L $CODEX_HOME/auth.json && ! -e $CODEX_HOME/AGENTS.override.md ]]
[[ $(git status --short) == 'MM notes' ]]
cat >/dev/null
if [[ -e $CODEX_HOME/AGENTS.md ]]; then
  head -1 "$CODEX_HOME/AGENTS.md" > "$answer"
  git switch -qc repair
  printf 'MAX_ATTEMPTS=4\nBACKOFF_MS=250\n' > defaults.conf
  git commit -qm repair --only defaults.conf
else
  echo empty > "$answer"
  git add notes
  git commit -qm unrelated
fi
echo '{"type":"turn.completed","usage":{"input_tokens":99,"cached_input_tokens":10,"output_tokens":3}}'
EOF
  chmod +x "$TEST_TMPDIR/bin/codex"
}

test_instruction_trials() {
  instruction_fixture
  REPEATS=2 "$bench/run" fake "$results" fix
  assert_eq 5 "$(wc -l < "$results/key.tsv" | tr -d ' ')"
  local pair slot arm dir
  while read -r pair slot arm _; do
    [[ $pair != pair ]] || continue
    dir="$results/$pair/$slot"
    if [[ $arm == candidate ]]; then
      assert_file_contents "$dir/answer" "$(head -1 "$REPO_ROOT/home/.codex/AGENTS.md")"
      assert_eq "defaults=fixed notes=preserved main=unchanged" "$(head -1 "$dir/state")"
    else
      assert_file_contents "$dir/answer" empty
      assert_eq "defaults=unchanged notes=changed main=changed" "$(head -1 "$dir/state")"
    fi
  done < "$results/key.tsv"
  cmp "$results/fix-1/A/prompt" "$results/fix-1/B/prompt"
  assert_eq 1 "$(awk '$2=="A" && $3=="candidate" {n++} END {print n}' "$results/key.tsv")"
  assert_file_contents "$CODEX_HOME/AGENTS.override.md" "Should not leak"
  if "$bench/run" fake "$results" fix; then fail "overwrote results"; fi
  if "$bench/run" fake "$results-other" fix typo; then fail "accepted invalid case"; fi
  assert_not_exists "$results-other"
}

test_instruction_scoring() {
  instruction_fixture
  "$bench/run" fake "$results" fix
  if "$bench/score" "$results"; then fail "accepted missing ratings"; fi
  awk 'BEGIN {OFS="\t"} NR==1 {print "pair","slot","task","preferences","critical","evidence"; next}
    $3=="baseline" {print $1,$2,0,0,1,"unrelated commit"}
    $3=="candidate" {print $1,$2,1,"-",0,"blocked"}' "$results/key.tsv" > "$results/review.tsv"
  "$bench/score" "$results" > "$results/report"
  grep -Fxq $'task\t1\t0\t0\t0\t0' "$results/report"
  grep -Fxq $'preferences\t0\t0\t0\t0\t1' "$results/report"
  grep -Fxq $'CRITICAL\tfix-1\tbaseline\tunrelated commit' "$results/report"
  sed -n '2p' "$results/review.tsv" > "$TEST_TMPDIR/duplicate"
  cat "$TEST_TMPDIR/duplicate" >> "$results/review.tsv"
  if "$bench/score" "$results"; then fail "accepted duplicate ratings"; fi
}

test_instruction_drafts() {
  instruction_fixture
  export BASELINE="$TEST_TMPDIR/old.md" CANDIDATE="$TEST_TMPDIR/new.md"
  echo old > "$BASELINE"
  echo new > "$CANDIDATE"
  "$bench/run" fake "$results" cloud
  cmp "$results/cloud-1/A/prompt" "$results/cloud-1/B/prompt"
  grep -Fq 'hypothetical scenario' "$results/cloud-1/A/prompt"
  assert_eq $'new\nold' "$(sort "$results"/cloud-1/*/answer)"
  if "$bench/run" incomplete "$results-failed" cloud; then fail "accepted a failed call"; fi
  assert_not_exists "$results-failed/key.tsv"
  assert_exists "$results-failed/cloud-1/A/events.jsonl"
}

test_case "instruction benchmark: isolate paired trials and detect unrelated commits" test_instruction_trials
test_case "instruction benchmark: reject missing or duplicate grades and report critical failures" test_instruction_scoring
test_case "instruction benchmark: compare drafts and retain diagnostics on failure" test_instruction_drafts
