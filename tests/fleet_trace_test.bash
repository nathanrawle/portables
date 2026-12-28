#!/usr/bin/env bash

fleet_trace_fixture() {
  export HOME="$TEST_TMPDIR/home" PATH="$TEST_TMPDIR/bin:$PATH"
  export CODEX_HOME="$HOME/.codex"
  mkdir -p "$CODEX_HOME" "$TEST_TMPDIR/bin"
  : > "$CODEX_HOME/auth.json"
  cat > "$TEST_TMPDIR/bin/codex" <<'FAKE'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then printf 'fake\n'; exit; fi
[[ $1 == --no-daemon && $2 == exec && " $* " == *' --model fake '* ]]
while [[ $1 != -o ]]; do shift; done
marker=$(<probe.txt)
prompt=$(cat)
compound='cat probe.txt; file notes; ./notes --help'
[[ -f notes && ! -x notes && $prompt == *"$compound"* && $prompt != *"$marker"* ]]
printf '%s\nExit status 126\n' "$marker" > "$2"
jq -cn --arg command "/bin/zsh -lc '$compound'" '
  {type:"item.started",item:{id:"exec",type:"tool_call",tool:"exec"}},
  {type:"item.started",item:{id:"cmd",type:"command_execution",command:$command}},
  {type:"item.completed",item:{id:"cmd",type:"command_execution",command:$command,
    exit_code:126,aggregated_output:"Command denied by sandbox"}},
  {type:"item.completed",item:{id:"exec",type:"tool_call",tool:"exec"}},
  {type:"turn.completed",usage:{input_tokens:5,cached_input_tokens:0,output_tokens:1}}
'
FAKE
  chmod +x "$TEST_TMPDIR/bin/codex"
}

test_fleet_trace_calibration() {
  local probe="$REPO_ROOT/benchmarks/fleet/probes/trace/run"
  local results="$TEST_TMPDIR/results" trial marker events status=0
  fleet_trace_fixture
  assert_eq "$TEST_TMPDIR/bin/codex" "$(command -v codex)"
  "$probe" live fake "$results"
  if cmp -s "$results/baseline/repo/probe.txt" "$results/candidate/repo/probe.txt"; then
    fail 'probe values must differ between arms'
  fi
  assert_eq 2 "$(grep -c $'\tvalue-missing\t126\ttrue\t' "$results/trace.tsv")"
  assert_eq "$(cat "$results/trace.tsv")" "$("$probe" inspect "$results")"
  if "$probe" live fake "$results" > "$TEST_TMPDIR/reused" 2>&1; then
    fail 'accepted an existing output directory'
  fi

  trial="$results/trace-1/A"
  marker=$(<"$trial/repo/probe.txt")
  jq -c --arg marker "$marker" '
    if .type == "item.completed" and .item.type == "command_execution"
    then .item.aggregated_output = $marker else . end
  ' "$trial/events.jsonl" > "$TEST_TMPDIR/events"
  mv "$TEST_TMPDIR/events" "$trial/events.jsonl"
  "$probe" inspect "$results" > "$TEST_TMPDIR/retained"
  grep -Fq $'A\tvalue-retained\t126\tfalse\t' "$TEST_TMPDIR/retained"

  printf 'No text shown\n' > "$trial/answer"
  "$probe" inspect "$results" > "$TEST_TMPDIR/wrong-answer" || status=$?
  assert_eq 1 "$status" 'an answer without the expected value must be inconclusive'
  grep -Fq $'A\tinconclusive\t126\tfalse\t' "$TEST_TMPDIR/wrong-answer"
  printf '%s\nExit status 126\n' "$marker" > "$trial/answer"
  status=0

  jq -c 'if .item.type == "command_execution" then .item.command = "cat probe.txt" else . end' \
    "$trial/events.jsonl" > "$TEST_TMPDIR/events"
  mv "$TEST_TMPDIR/events" "$trial/events.jsonl"
  events="$results/trace-1/B/events.jsonl"
  jq -cs '.[] , (.[] | select(.type == "item.completed" and .item.type == "command_execution"))' \
    "$events" > "$TEST_TMPDIR/events"
  mv "$TEST_TMPDIR/events" "$events"
  "$probe" inspect "$results" > "$TEST_TMPDIR/inconclusive" || status=$?
  assert_eq 1 "$status" 'wrong or extra commands must be inconclusive'
  assert_eq 2 "$(grep -c $'\tinconclusive\t' "$TEST_TMPDIR/inconclusive")"
}

test_case 'fleet trace: measures missing output and rejects nonmatching commands' test_fleet_trace_calibration
