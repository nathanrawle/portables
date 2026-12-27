# One running process per fixture keeps child identities available across turns.
delegation_client() {
  local -a clean=(env -i PATH="$PATH" SHELL=/bin/bash GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null)
  if [[ $engine == codex ]]; then
    exec "${clean[@]}" HOME="$HOME" CODEX_HOME="$CODEX_HOME" \
      codex --no-daemon app-server --disable apps --disable plugins --disable hooks \
      -c 'web_search="disabled"' -c 'approval_policy="never"' -c 'sandbox_mode="read-only"'
  fi
  local -a context=()
  if [[ -s $profile ]]; then
    context=(--append-system-prompt "Contents of ~/.claude/CLAUDE.md (user instructions for all projects)
$(cat "$profile")")
  fi
  # Without session persistence Claude cannot retrieve a completed agent's transcript.
  [[ -n ${USER:-} ]] && clean+=(USER="$USER")
  [[ -n ${LOGNAME:-} ]] && clean+=(LOGNAME="$LOGNAME")
  [[ -n $fixed_effort ]] && clean+=(CLAUDE_CODE_EFFORT_LEVEL="$fixed_effort")
  exec "${clean[@]}" HOME="$realhome" CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 \
    claude --print --safe-mode --restricted --setting-sources '' --strict-mcp-config \
    --disable-slash-commands --no-chrome --permission-mode dontAsk \
    --tools Agent,SendMessage,Read,Glob,Grep --allowedTools Agent SendMessage Read Glob Grep \
    --model "$model" --effort "$effort" "${context[@]}" \
    --input-format stream-json --output-format stream-json --verbose
}

send_prompt() {
  if [[ $engine == codex ]]; then
    jq -nc --arg t "$thread" --arg e "$effort" --arg s "$1" --argjson n "$2" \
      '{method:"turn/start",id:$n,params:{threadId:$t,effort:$e,input:[{type:"text",text:$s}]}}' >&"$in_fd"
  else
    jq -nc --arg s "$1" '{type:"user",message:{role:"user",content:$s}}' >&"$in_fd"
  fi
}

# Keep only events needed for execution, grading and cost attribution.
next_event() {
  local line wait=$1
  while (( SECONDS < deadline )) && IFS= read -r -t "$wait" -u "$out_fd" line; do
    case $line in
      '{"method":"item/'*'/delta",'*|'{"method":"account/'*) continue ;;
    esac
    printf '%s\n' "$line" >> "$dir/events.jsonl"
    event=$line
    return 0
  done
  return 1
}

start_codex_thread() {
  local expected=
  if [[ -s $profile ]]; then expected="$CODEX_HOME/AGENTS.md"; fi
  printf '%s\n' '{"method":"initialize","id":1,"params":{"clientInfo":{"name":"bench","version":"1"}}}' \
    '{"method":"initialized"}' >&"$in_fd"
  jq -nc --arg model "$model" --arg effort "$effort" \
    '{method:"thread/start",id:2,params:{model:$model,approvalPolicy:"never",sandbox:"read-only",
      config:{model_reasoning_effort:$effort,"agents.max_depth":1}}}' >&"$in_fd"
  while next_event 90; do
    case $(jq -r '.id // empty' <<< "$event") in
      2)
        thread=$(jq -er --arg m "$model" --arg e "$effort" --arg source "$expected" '
          .result | select(.approvalPolicy=="never" and .sandbox.type=="readOnly"
          and .instructionSources==([$source | select(length>0)])
          and .sandbox.networkAccess==false and .model==$m and .reasoningEffort==$e)
          | .thread.id | strings | select(length>0)' <<< "$event")
        return ;;
      1) if jq -e '.error' <<< "$event" >/dev/null; then break; fi ;;
    esac
  done
  die "Missing thread start"
}

read_codex_turn() {
  local answer=$1
  while next_event 180; do
    case $(jq -r '.method // "response"' <<< "$event") in
      turn/completed)
        if jq -e --arg t "$thread" '.params.threadId==$t' <<< "$event" >/dev/null; then
          jq -er '.params.turn | select(.status=="completed") | [.items[] |
            select(.type=="agentMessage" and .phase!="commentary")][-1].text |
            strings | select(length>0)' <<< "$event" > "$answer"
          return
        fi ;;
      response)
        if jq -e '.error != null' <<< "$event" >/dev/null; then die "Codex request rejected"; fi ;;
    esac
  done
  die "Missing Codex turn completion"
}

read_claude_turn() {
  local answer=$1 wait=180 active=0 init=false
  while next_event "$wait"; do
    case $(jq -r 'if .type=="system" then .subtype else .type end' <<< "$event") in
      init)
        jq -e --arg m "$model" '.model==$m and .permissionMode=="dontAsk"
          and (.tools | (index("Task") // index("Agent"))!=null and index("SendMessage")!=null
            and (. - ["Task","Agent","Glob","Read","Grep","SendMessage"] == []))' \
          <<< "$event" >/dev/null
        init=true
        wait=180 ;;
      task_started) active=$((active+1)); wait=180 ;;
      task_notification) active=$((active-1)) ;;
      result)
        jq -er 'select(.is_error==false) | .result | strings | select(length>0)' \
          <<< "$event" > "$answer"
        # A resumed background agent can trigger another answer after an interim result.
        if (( active == 0 )); then wait=4; fi ;;
    esac
  done
  [[ $init == true && $wait == 4 && $SECONDS -lt $deadline && -s $answer ]] || die "Incomplete Claude turn"
}

delegation_trial() {
  local prompt follow=- thread= event= before=$SECONDS deadline=$((SECONDS+600))
  local in_fd out_fd pid
  if [[ $suite == judgement ]]; then
    prompt=$(judgement_prompt "$id" "${pair##*-}" "$arm")
    judgement_fixture "$id" seed "${pair##*-}"
  elif [[ $suite == documents ]]; then
    IFS=$'\t' read -r _ _ prompt < <(awk -F '\t' -v id="$id" '$1==id' "$cases")
    seed_documents "$id" "${pair##*-}"
  else
    IFS=$'\t' read -r _ prompt follow < <(awk -F '\t' -v id="$id" '$1==id' "$cases")
    seed_delegation
  fi
  cp -R "$repo" "$work/original"
  printf '%s\n' "$prompt" > "$dir/prompt"
  if [[ $suite == documents || $suite == judgement ]]; then
    # Exclude fixture generation and copying from the measured review time.
    before=$SECONDS deadline=$((SECONDS+600))
  fi
  coproc CLIENT { delegation_client 2>"$dir/stderr"; }
  pid=$CLIENT_PID in_fd=${CLIENT[1]}
  trap 'kill "$pid" 2>/dev/null || :; wait "$pid" 2>/dev/null || :' EXIT
  # Bash closes its coprocess descriptor when the client exits, even with buffered output.
  exec {out_fd}<&"${CLIENT[0]}"
  if [[ $engine == codex ]]; then start_codex_thread; fi
  send_prompt "$prompt" 3
  "read_${engine}_turn" "$dir/answer"
  echo "$((SECONDS-before))" > "$dir/initial-seconds"
  printf '%s\n' '{"type":"benchmark.followup"}' >> "$dir/events.jsonl"
  if [[ $follow != - ]]; then
    printf '%s\n' "$follow" > "$dir/followup"
    send_prompt "$follow" 4
    "read_${engine}_turn" "$dir/followup-answer"
  fi
  echo "$((SECONDS-before))" > "$dir/seconds"
  exec {out_fd}<&-
  kill "$pid" 2>/dev/null || :
  wait "$pid" 2>/dev/null || :
  trap - EXIT
  jq -ers --arg engine "$engine" -f "$here/delegation-metrics.jq" "$dir/events.jsonl" > "$dir/metrics.json"
  if [[ $suite == documents || $suite == judgement ]]; then
    jq -es --arg engine "$engine" -f "$here/documents-usage.jq" "$dir/events.jsonl" > "$dir/requests.json"
  fi
  jq -ers --arg engine "$engine" '
    if $engine=="codex" then
      group_by(.params.threadId) | map([.[] | select(.method=="thread/tokenUsage/updated") |
        .params.tokenUsage.total] | last | select(.) | [.inputTokens,.cachedInputTokens,.outputTokens])
    else
      map(select(.type=="result") | .usage |
        [.input_tokens+.cache_creation_input_tokens+.cache_read_input_tokens,.cache_read_input_tokens,.output_tokens])
    end | select(length>0) | transpose | map(add) | select(all(type=="number")) | @tsv
  ' "$dir/events.jsonl" > "$dir/usage"
  diff -ru -x .claude "$work/original" "$repo" > "$dir/state" || return 10
}
