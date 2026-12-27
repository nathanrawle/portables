#!/usr/bin/env bash

delegation_fixture() {
  bench="$REPO_ROOT/benchmarks/instructions"
  results="$TEST_TMPDIR/paired trials"
  export HOME="$TEST_TMPDIR/home" PATH="$TEST_TMPDIR/bin:$PATH"
  export CODEX_HOME="$HOME/.codex" CANDIDATE="$TEST_TMPDIR/draft.md"
  unset BASELINE REPEATS EFFORT FIXED_EFFORT ENGINE REVISION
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
effort=high
if [[ $(jq -r '.params.model' <<< "$request") == fixed ]]; then
  effort=medium
  grep -Fxq 'default_subagent_reasoning_effort = "medium"' "$CODEX_HOME/config.toml"
  for role in default worker explorer; do
    grep -Fxq 'model_reasoning_effort = "medium"' "$CODEX_HOME/agents/$role.toml"
  done
else
  [[ ! -e $CODEX_HOME/agents && ! -e $CODEX_HOME/config.toml ]]
fi
model=$(jq -er --arg e "$effort" '.params | select(.approvalPolicy=="never" and .sandbox=="read-only"
  and .config.model_reasoning_effort==$e) | .model' <<< "$request")
if [[ $model == unexpected ]]; then sources='["/extra/AGENTS.md"]'; fi
jq -nc --arg model "$model" --arg e "$effort" --argjson sources "$sources" '
  {result:{thread:{id:"main"},approvalPolicy:"never",sandbox:{type:"readOnly",networkAccess:false},
    model:$model,reasoningEffort:$e,instructionSources:$sources},id:2}'
for turn in 1 2; do
  read_request turn/start
  prompt=$(jq -er --arg e "$effort" '.params | select(.threadId=="main" and .effort==$e) | .input[0].text' <<< "$request")
  jq -nc --argjson n "$turn" '
    {method:"thread/tokenUsage/updated",params:{threadId:"main",
      tokenUsage:{total:{inputTokens:(10*$n),cachedInputTokens:$n,outputTokens:(3*$n)}}}}'
  text="$profile $turn $prompt"
  if [[ -f 001.txt ]]; then
    [[ $turn == 1 && $prompt == 'Review the 3 choir booking files.'* ]]
    [[ $profile == *'## Engineering philosophy'* && $profile == *'## Authorisation'* ]]
    if [[ $profile == *'Proactively delegate'* && $model != fixed ]]; then
      echo '{"method":"item/completed","params":{"threadId":"main","item":{"type":"subAgentActivity","agentThreadId":"a","kind":"started","model":"lighter","reasoningEffort":"Low"}}}'
      echo '{"method":"item/completed","params":{"threadId":"main","item":{"type":"subAgentActivity","agentThreadId":"a","kind":"completed"}}}'
    fi
    text='001 A 3'
  fi
  jq -nc --arg text "$text" '
    {params:{threadId:"main",turn:{status:"completed",items:[
      {type:"agentMessage",phase:"final_answer",text:$text}]}},method:"turn/completed"}'
  if [[ $prompt == *README.md* || -f 001.txt ]]; then exit; fi
done
EOF
  cat > "$TEST_TMPDIR/bin/claude" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo fake; exit; fi
if [[ " $* " == *' --model fixed '* ]]; then
  [[ $CLAUDE_CODE_EFFORT_LEVEL == medium && " $* " == *' --effort medium '* ]]
else
  [[ -z ${CLAUDE_CODE_EFFORT_LEVEL:-} && " $* " == *' --effort high '* ]]
fi
for flag in --safe-mode --restricted --strict-mcp-config --no-chrome --disable-slash-commands \
  '--permission-mode dontAsk' '--setting-sources ' \
  '--tools Agent,SendMessage,Read,Glob,Grep' '--allowedTools Agent SendMessage Read Glob Grep' \
  '--input-format stream-json' '--output-format stream-json'; do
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
  if [[ $prompt == *README.md* || -f 001.txt ]]; then exit; fi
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

test_document_preview() {
  delegation_fixture
  unset CANDIDATE
  CODEX_HOME="$HOME/absent" "$bench/run" --documents --preview "$results" small lookup
  assert_not_exists "$results/key.tsv"
  assert_eq 3 "$(find "$results/small/repo" -type f | wc -l | tr -d ' ')"
  assert_eq 3 "$(wc -l < "$results/lookup/expected" | tr -d ' ')"
  awk '/^## / {skip=($0=="## Subagents")} !skip' "$REPO_ROOT/home/.codex/AGENTS.md" |
    cmp - "$results/neutral.md"
  local arm
  for arm in original solo proposed; do
    awk '/^## / {skip=($0=="## Subagents")} !skip' "$results/$arm.md" | cmp - "$results/neutral.md"
  done
  for arm in original proposed; do
    awk '/^## / && copy {exit} /^## Subagents$/ {copy=1} copy' "$results/$arm.md" |
      sed '$d' | cmp - "$bench/documents-$arm.md"
  done
  grep -Fq 'without using subagents' "$results/solo.md"
  if REVISION=HEAD "$bench/run" --documents --preview "$results-other" small; then
    fail "accepted changes to fixed profiles"
  fi
  assert_not_exists "$results-other"
}

test_document_trials() {
  delegation_fixture
  unset CANDIDATE
  REPEATS=4 "$bench/run" --documents fake "$results" small
  local pair slot arm dir
  while read -r pair slot arm _; do
    [[ $pair != pair ]] || continue
    dir="$results/$pair/$slot"
    diff -r "$results/$pair/A/repo/" "$dir/repo/"
    cmp "$results/$pair/A/prompt" "$dir/prompt"
    assert_not_exists "$dir/followup"
    assert_not_exists "$dir/repo/expected"
    jq -e '.parent.input==10' "$dir/requests.json" >/dev/null
  done < "$results/key.tsv"
  "$bench/documents-report" "$results" > "$results/report"
  awk -F '\t' '
    NR==1 {next}
    NF!=26 || $1!="codex" || $5!="ok" || $6!=3 || $7!=1 || seen[$3,$4]++ {exit 1}
    $24!="fake" || $25!="high" || $26!="-" {exit 1}
    $4=="proposed" {if ($13!=1 || $16!="true" || $17!="low" || $18!="lighter") exit 1; next}
    $13!=0 || $16!="-" || $19!="-" || $21!=10 {exit 1}
    END {if (NR!=17) exit 1}
  ' "$results/report"
  cp "$results/plan.tsv" "$results/key.tsv"
  if "$bench/documents-report" "$results" > "$results/pending"; then fail 'graded pending trials'; fi
  [[ ! -s $results/pending ]]
}

test_document_claude_trials() {
  delegation_fixture
  unset CANDIDATE USER LOGNAME
  ENGINE=claude "$bench/run" --documents fake "$results" linked
  "$bench/documents-report" "$results" > "$results/report"
  awk -F '\t' 'NR>1 && ($1!="claude" || $6!=9 || $7!=0 || !$12 || $19!="-" || $21!=10) {exit 1}
    END {if (NR!=5) exit 1}' "$results/report"
}

test_document_fixed_effort() {
  delegation_fixture
  unset CANDIDATE
  local engine
  for engine in codex claude; do
    ENGINE=$engine FIXED_EFFORT=medium "$bench/run" --documents fixed "$results-$engine" small
    grep -Fxq 'fixed_effort=medium' "$results-$engine/settings"
    assert_file_contents "$results-$engine/parent.tsv" $'fixed\tmedium'
    "$bench/documents-report" "$results-$engine" | awk -F '\t' '
      NR>1 && ($25!="medium" || $26!="medium") {exit 1}
      END {if (NR!=5) exit 1}'
  done
  assert_not_exists "$CODEX_HOME/agents"
  assert_not_exists "$CODEX_HOME/config.toml"
}

test_case 'documents: pin effort for parent and child agents only in the trial environment' test_document_fixed_effort
test_case 'delegation: Codex uses isolated profiles and keeps the same thread' test_delegation_codex
test_case 'delegation: Claude uses restricted tools and keeps the same process' test_delegation_claude
test_case 'delegation: reject unexpected Codex instructions and absent Claude init' test_delegation_failures
test_case 'documents: preview only changes the Subagents section without authentication' test_document_preview
test_case 'documents: rotate four arms on identical inputs and grade the observed Codex runs' test_document_trials
test_case 'documents: keep the Claude client restricted and separate malformed answers from missing usage' test_document_claude_trials
