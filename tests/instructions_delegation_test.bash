#!/usr/bin/env bash

delegation_fixture() {
  bench="$REPO_ROOT/benchmarks/instructions"
  results="$TEST_TMPDIR/paired trials"
  export HOME="$TEST_TMPDIR/home" PATH="$TEST_TMPDIR/bin:$PATH"
  export CODEX_HOME="$HOME/.codex" CANDIDATE="$TEST_TMPDIR/draft.md"
  unset BASELINE REPEATS EFFORT ENGINE REVISION
  mkdir -p "$TEST_TMPDIR/bin" "$CODEX_HOME"
  touch "$CODEX_HOME/auth.json"
  echo unrelated > "$CODEX_HOME/AGENTS.md"
  echo candidate > "$CANDIDATE"

  # Echo the received prompt, profile and process-local turn number in the answer.
  cat > "$TEST_TMPDIR/bin/codex" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo fake; exit; fi
[[ $1 == --no-daemon && $2 == app-server ]]
[[ -L $CODEX_HOME/auth.json && $CODEX_HOME == "$HOME/.codex" ]]
profile=baseline
sources='[]'
if [[ -f $CODEX_HOME/AGENTS.md ]]; then
  profile=$(cat "$CODEX_HOME/AGENTS.md")
  sources=$(jq -nc --arg path "$CODEX_HOME/AGENTS.md" '[$path]')
fi
read_request() {
  IFS= read -r -t 30 request
  jq -e --arg method "$1" '.method==$method' <<< "$request" >/dev/null
}
read_request initialize
echo '{"id":1,"result":{}}'
read_request initialized
read_request thread/start
model=$(jq -er '.params | select(.approvalPolicy=="never" and .sandbox=="read-only"
  and .config.model_reasoning_effort=="high") | .model' <<< "$request")
if [[ $model == unexpected ]]; then sources='["/extra/AGENTS.md"]'; fi
jq -nc --arg model "$model" --argjson sources "$sources" '
  {result:{thread:{id:"main"},approvalPolicy:"never",sandbox:{type:"readOnly",networkAccess:false},
    model:$model,reasoningEffort:"high",instructionSources:$sources},id:2}'
for turn in 1 2; do
  read_request turn/start
  prompt=$(jq -er '.params | select(.threadId=="main" and .effort=="high") | .input[0].text' <<< "$request")
  jq -nc --argjson n "$turn" '
    {method:"thread/tokenUsage/updated",params:{threadId:"main",
      tokenUsage:{total:{inputTokens:(10*$n),cachedInputTokens:$n,outputTokens:(3*$n)}}}}'
  jq -nc --arg text "$profile $turn $prompt" '
    {params:{threadId:"main",turn:{status:"completed",items:[
      {type:"agentMessage",phase:"final_answer",text:$text}]}},method:"turn/completed"}'
  if [[ $prompt == *README.md* ]]; then exit; fi
done
EOF
  cat > "$TEST_TMPDIR/bin/claude" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo fake; exit; fi
for flag in --safe-mode --restricted --strict-mcp-config --no-chrome --disable-slash-commands \
  '--permission-mode dontAsk' '--setting-sources ' \
  '--tools Agent,SendMessage,Read,Glob,Grep' '--allowedTools Agent SendMessage Read Glob Grep' \
  '--effort high' '--input-format stream-json' '--output-format stream-json'; do
  [[ " $* " == *" $flag "* ]]
done
[[ $CLAUDE_CODE_DISABLE_AUTO_MEMORY == 1 && $* != *--no-session-persistence* ]]
profile=baseline
while (( $# )); do
  case $1 in
    --model) model=$2 ;;
    --append-system-prompt) profile=${2##*$'\n'} ;;
  esac
  shift
done
for turn in 1 2; do
  IFS= read -r -t 30 request
  prompt=$(jq -er 'select(.type=="user" and .message.role=="user") | .message.content' <<< "$request")
  if [[ $model != missing ]]; then
    jq -nc --arg model "$model" '{type:"system",subtype:"init",model:$model,
      permissionMode:"dontAsk",tools:["Agent","SendMessage","Read","Glob","Grep"]}'
  fi
  jq -nc --arg text "$profile $turn $prompt" '{type:"result",subtype:"success",is_error:false,
    result:$text,usage:{input_tokens:8,cache_creation_input_tokens:1,cache_read_input_tokens:1,output_tokens:3}}'
  if [[ $prompt == *README.md* ]]; then exit; fi
done
EOF
  chmod +x "$TEST_TMPDIR/bin/"{codex,claude}
}

check_delegation_trials() {
  if ! ENGINE=$1 "$bench/run" --delegation fake "$results" "$2" typo; then
    cat "$results"/*-1/*/{diagnostics,stderr} >&2
    fail "unexpected $1 trial failure"
  fi
  local pair slot arm dir prompt follow count=0
  while read -r pair slot arm _; do
    [[ $pair != pair ]] || continue
    count=$((count+1))
    dir="$results/$pair/$slot"
    IFS=$'\t' read -r _ prompt follow < <(awk -F '\t' -v id="${pair%-*}" '$1==id' "$bench/delegation-cases.tsv")
    assert_file_contents "$dir/status" ok
    assert_file_contents "$dir/prompt" "$prompt"
    assert_file_contents "$dir/answer" "$arm 1 $prompt"
    if [[ $follow == - ]]; then
      assert_not_exists "$dir/followup"
      assert_not_exists "$dir/followup-answer"
      assert_file_contents "$dir/usage" $'10\t1\t3'
      jq -e '.children==0 and .reused==null' "$dir/metrics.json" >/dev/null
    else
      assert_file_contents "$dir/followup" "$follow"
      assert_file_contents "$dir/followup-answer" "$arm 2 $follow"
      assert_file_contents "$dir/usage" $'20\t2\t6'
      jq -e '.children==0 and .reused==0' "$dir/metrics.json" >/dev/null
    fi
  done < "$results/key.tsv"
  assert_eq 4 "$count"
  if "$bench/delegation-report" "$results"; then fail "accepted ungraded results"; fi
  awk 'BEGIN {OFS="\t"} NR==1 {print; next}
    /^typo-/ {print $1,$2,1,"-",0,"located typo"; next}
    {print $1,$2,5,4,0,"one missed finding"}' "$results/review.tsv" > "$results/graded"
  mv "$results/graded" "$results/review.tsv"
  "$bench/delegation-report" "$results" > "$results/report"
  assert_eq 5 "$(wc -l < "$results/report" | tr -d ' ')"
  awk -F '\t' -v engine="$1" 'NR>1 && ($1!=engine || NF!=23 || $9!=0 ||
    ($2=="typo-1" ? $16!="-" : ($16!=0 || $20!=20))) {exit 1}' "$results/report"
}

test_delegation_codex() {
  delegation_fixture
  check_delegation_trials codex audit
  assert_file_contents "$CODEX_HOME/AGENTS.md" unrelated
}

test_delegation_claude() {
  delegation_fixture
  check_delegation_trials claude directed
}

test_delegation_failures() {
  delegation_fixture
  if "$bench/run" --delegation unexpected "$results" typo; then fail 'accepted extra instructions'; fi
  assert_eq 2 "$(grep -c $'\terror$' "$results/key.tsv")"
  if ENGINE=claude "$bench/run" --delegation missing "$results-other" typo; then fail 'accepted missing init'; fi
  assert_eq 2 "$(grep -c $'\terror$' "$results-other/key.tsv")"
}

test_case 'delegation: Codex uses isolated profiles and keeps the same thread' test_delegation_codex
test_case 'delegation: Claude uses restricted tools and keeps the same process' test_delegation_claude
test_case 'delegation: reject unexpected Codex instructions and absent Claude init' test_delegation_failures
