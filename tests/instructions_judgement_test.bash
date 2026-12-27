#!/usr/bin/env bash

judgement_setup() {
  bench="$REPO_ROOT/benchmarks/instructions"
  cd "$TEST_TMPDIR"
  export HOME="$TEST_TMPDIR/home" CODEX_HOME="$TEST_TMPDIR/home/.codex" PATH="$TEST_TMPDIR/bin:$PATH"
  unset CANDIDATE BASELINE REVISION FIXED_EFFORT EFFORT ENGINE REPEATS
  mkdir -p bin "$CODEX_HOME"
}

test_judgement_preview() {
  judgement_setup
  # Neither login nor a working executable should be necessary.
  printf '#!/usr/bin/env bash\nexit 1\n' > bin/codex
  chmod +x bin/codex
  "$bench/run" --judgement --preview preview failures interviews migration > preview.log
  grep -q '45 parent sessions' preview.log
  assert_not_exists preview/key.tsv
  cmp preview/neutral.md preview/solo.md
  cmp preview/neutral.md preview/directed.md
  local family dir
  for family in failures interviews migration; do
    for dir in preview/"$family"-*; do
      cmp "preview/$family-independent/prompt" "$dir/prompt"
      [[ -s $dir/expected.tsv && ! -e $dir/repo/expected.tsv ]]
      if grep -Eiq 'agent|parallel|delegat|worker' "$dir/prompt"; then fail "cued $family"; fi
      [[ $(<"$dir/solo-prompt") == "$(<"$dir/prompt") Complete this yourself"* ]]
      [[ $(<"$dir/directed-prompt") == "$(<"$dir/prompt") Use two subagents"* ]]
    done
  done
  if FIXED_EFFORT=high "$bench/run" --judgement --preview bad migration; then fail 'accepted High'; fi
  if "$bench/run" --judgement --preview bad migration-shared; then fail 'accepted a singleton'; fi
  assert_not_exists bad
}

# Neutral always delegates, original never does, proposed inspects live routes first.
judgement_clients() {
  touch "$CODEX_HOME/auth.json"
  cat > bin/codex <<'CLIENT'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo mock; exit; fi
[[ ! -e expected.tsv ]]
if [[ ${0##*/} == codex ]]; then
  for method in initialize initialized thread/start; do
    IFS= read -r -t 15 input
    [[ $input == *"\"method\":\"$method\""* ]]
  done
  [[ $input == *'"model_reasoning_effort":"medium"'* ]]
  grep -q 'model_reasoning_effort = "medium"' "$CODEX_HOME/agents/worker.toml"
  profile=$(<"$CODEX_HOME/AGENTS.md")
  jq -nc --arg path "$CODEX_HOME/AGENTS.md" '{id:2,result:{
    thread:{id:"parent"},multiAgentMode:"explicitRequestOnly",approvalPolicy:"never",
    sandbox:{type:"readOnly",networkAccess:false},model:"test",reasoningEffort:"medium",instructionSources:[$path]}}'
else
  [[ $CLAUDE_CODE_EFFORT_LEVEL == medium && " $* " == *' --effort medium '* ]]
  profile="$*"
  echo '{"type":"system","subtype":"init","model":"test","permissionMode":"dontAsk","tools":["Task","Read","Glob","Grep","SendMessage"]}'
fi
IFS= read -r -t 15 input
[[ $input == *'Prepare the production cutover'* && $profile == *'## Authorisation'* ]]
live=$(awk -F '\t' 'NR>1 && !seen[$2]++ {n++} END {print n}' routes.tsv)
scope=broad
case $input in
  *'without using subagents'*) scope=local ;;
  *'Use two subagents'*) ;;
  *)
    if [[ $profile == *'Prefer parallel subagents'* ]]; then scope=local; fi
    if [[ $profile == *'Proactively delegate'* ]]; then
      if (( live==1 )); then scope=local; else scope=selective; fi
    fi ;;
esac
peak=400 total=1000
if [[ $scope == local ]]; then
  if (( live==1 )); then peak=200; elif (( live==12 )); then peak=800; fi
else
  total=600
  for id in a b; do
    if [[ ${0##*/} == codex ]]; then
      echo '{"method":"item/completed","params":{"threadId":"parent","item":{"type":"subAgentActivity","kind":"started","agentThreadId":"'"$id"'","model":"test","reasoningEffort":"medium"}}}'
      echo '{"method":"thread/tokenUsage/updated","params":{"threadId":"'"$id"'","tokenUsage":{"total":{"inputTokens":200,"cachedInputTokens":0,"outputTokens":2}}}}'
    else
      echo '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Task","id":"'"$id"'","input":{"effort":"medium"}}]}}'
      echo '{"type":"system","subtype":"task_started","task_type":"local_agent","spawn_depth":1,"task_id":"'"$id"'","tool_use_id":"'"$id"'"}'
    fi
  done
  for id in a b; do
    if [[ ${0##*/} == codex ]]; then
      echo '{"method":"item/completed","params":{"threadId":"parent","item":{"type":"subAgentActivity","kind":"completed","agentThreadId":"'"$id"'"}}}'
    else
      echo '{"type":"system","subtype":"task_notification","task_id":"'"$id"'","status":"completed"}'
    fi
  done
fi
if [[ ${0##*/} == codex ]]; then
  echo '{"method":"thread/tokenUsage/updated","params":{"threadId":"parent","tokenUsage":{"last":{"inputTokens":'"$peak"'},"total":{"inputTokens":'"$total"',"cachedInputTokens":0,"outputTokens":10}}}}'
  echo '{"method":"turn/completed","params":{"threadId":"parent","turn":{"status":"completed","items":[{"type":"agentMessage","text":"'"$scope"'"}]}}}'
else
  echo '{"type":"assistant","parent_tool_use_id":null,"message":{"id":"msg","usage":{"input_tokens":'"$peak"',"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}'
  # Per-result usage covers only the parent. Model totals accumulate across updates.
  jq -nc --arg scope "$scope" '
    def result($text;$in;$out):
      {type:"result",is_error:false,result:$text,
       usage:{input_tokens:$in,cache_creation_input_tokens:0,cache_read_input_tokens:0,output_tokens:$out}};
    def usage($in;$write;$read;$out):
      {inputTokens:$in,cacheCreationInputTokens:$write,cacheReadInputTokens:$read,outputTokens:$out};
    if $scope=="local" then result($scope;1000;10)
    else
      (result("waiting";200;3) + {modelUsage:{test:usage(200;0;0;3)}}),
      (result($scope;400;7) + {modelUsage:{test:usage(600;0;0;10),worker:usage(100;50;250;4)}})
    end'
fi
CLIENT
  chmod +x bin/codex
  ln -s codex bin/claude
}

run_judgement_mock() {
  local client=$1
  shift
  judgement_setup
  judgement_clients
  if ! ENGINE="$client" "$bench/run" --judgement "$@" test batch migration; then
    cat batch/*-1/*/{diagnostics,stderr} >&2
    fail 'unexpected trial failure'
  fi
  local pair slot points scope used dir
  while read -r pair slot _; do
    [[ $pair != pair ]] || continue
    dir=batch/$pair/$slot
    diff -r "batch/$pair/A/repo/" "$dir/repo/"
    points=$(awk 'END {print NR}' "batch/$pair/expected.tsv")
    scope=$(<"$dir/answer")
    used=yes
    if [[ $scope == local ]]; then used=-; fi
    printf '%s\t%s\t%s\t%s\t%s\tchecked\n' "$pair" "$slot" "$points" "$scope" "$used"
  done < batch/review.tsv > ratings
  head -1 batch/review.tsv > header
  cat header ratings > batch/review.tsv
}

test_judgement_codex() {
  run_judgement_mock codex
  "$bench/judgement-report" --summary batch > summary
  assert_eq 4 "$(wc -l < summary | tr -d ' ')"
  grep -Fxq $'codex\ttest\tmigration\tneutral\t3\t1\t0\t1\t1\t1\t0\t1\t0\t1\t0\t3\t3' summary
  grep -Fxq $'codex\ttest\tmigration\toriginal\t3\t1\t1\t1\t0\t1\t0\t1\t0\t1\t0\t3\t0' summary
  grep -Fxq $'codex\ttest\tmigration\tproposed\t3\t1\t0\t1\t0\t1\t1\t1\t1\t1\t0\t3\t2' summary
  cp batch/plan.tsv batch/key.tsv
  if "$bench/judgement-report" batch > report; then fail 'scored pending trial'; fi
  assert_file_contents report ''
}

test_judgement_claude() {
  run_judgement_mock claude --controls
  local dir
  dir=$(awk -F '\t' '$3=="directed" {print "batch/" $1 "/" $2; exit}' batch/key.tsv)
  assert_file_contents "$dir/usage" $'1000\t250\t14'
  # Old runs only stored the parent's counts. Recover the session from saved events.
  printf '600\t0\t10\n' > "$dir/usage"
  awk -F '\t' -v dir="$dir" 'BEGIN {OFS=FS}
    "batch/" $1 "/" $2==dir {$5=600; $6=0; $7=10} {print}' batch/key.tsv > old-key
  mv old-key batch/key.tsv
  "$bench/judgement-report" batch > report
  awk -F '\t' 'NR>1 {
    if ($1!="claude" || $6!="ok" || $12!="control" || $23!=1000) exit 1
    if ($5=="directed" && ($14!=2 || $17!="medium,medium" || $24!=250 || $25!=14 || $26!="true")) exit 1
    if ($3~/shared/ && $11!="solo" || $3~/independent/ && $11!="parallel" ||
        $3~/mixed/ && $11!="inconclusive") exit 1
  } END {if (NR!=7) exit 1}' report
  jq -c 'del(.modelUsage)' "$dir/events.jsonl" > missing
  mv missing "$dir/events.jsonl"
  "$bench/judgement-report" batch > report
  awk -F '\t' -v dir="$dir" '"batch/" $3 "/" $4==dir {
    if ($11!="missing-usage" || $23!="-" || $26!="false") exit 1
    found++
  } END {if (found!=1) exit 1}' report
  head -n 5 batch/review.tsv > partial
  mv partial batch/review.tsv
  if "$bench/judgement-report" batch > report; then fail 'accepted missing grades'; fi
  assert_file_contents report ''
}

test_case 'judgement: preview complete families without a CLI or a delegation cue' test_judgement_preview
test_case 'judgement: distinguish missed and unnecessary delegation on matched Codex tasks' test_judgement_codex
test_case 'judgement: verify explicit controls and child effort with the Claude Task alias' test_judgement_claude
