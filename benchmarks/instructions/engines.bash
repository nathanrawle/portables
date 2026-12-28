#!/usr/bin/env bash

# Keep checkout configuration and the operator's session out of the trial.
run_codex() {
  local -a options=(--sandbox read-only --disable shell_tool --skip-git-repo-check)
  if [[ $mode == repo ]]; then
    options=(--sandbox workspace-write --add-dir "$PWD/.git"
      -c sandbox_workspace_write.exclude_slash_tmp=true
      -c sandbox_workspace_write.exclude_tmpdir_env_var=true)
  fi
  if [[ -n ${system_prompt:-} ]]; then
    options+=(-c "developer_instructions=$(jq -Rn --arg text "$system_prompt" '$text')")
  fi

  env -i PATH="$PATH" HOME="$HOME" CODEX_HOME="$CODEX_HOME" SHELL=/bin/bash \
    GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    codex --no-daemon exec -c 'approval_policy="never"' --ephemeral --ignore-user-config \
    --no-read-memories --no-subagents --web-search disabled --disable apps --disable plugins \
    --disable hooks --model "$model" --effort "$effort" "${options[@]}" \
    --json -o "$dir/answer" - < "$dir/prompt" > "$dir/events.jsonl" 2> "$dir/stderr"
}

run_claude() {
  # Safe mode disables automatic CLAUDE.md discovery. Retain the real home for Keychain.
  local context=${system_prompt:-} settings
  local -a options=(--tools '')
  local -a environment=(PATH="$PATH" HOME="$realhome" SHELL=/bin/bash)
  [[ -n ${USER:-} ]] && environment+=(USER="$USER")
  [[ -n ${LOGNAME:-} ]] && environment+=(LOGNAME="$LOGNAME")
  if [[ -s $profile ]]; then
    context+=$'\n\nContents of ~/.claude/CLAUDE.md (user instructions for all projects)\n'"$(cat "$profile")"
  fi
  if [[ $mode == repo ]]; then
    if [[ -f CLAUDE.md ]]; then
      context+=$'\n\nProject instructions from CLAUDE.md\n'"$(cat CLAUDE.md)"
    elif [[ -f AGENTS.md ]]; then
      context+=$'\n\nProject instructions from AGENTS.md\n'"$(cat AGENTS.md)"
    fi
    settings='{"sandbox":{"enabled":true,"failIfUnavailable":true,"autoAllowBashIfSandboxed":true,
      "allowUnsandboxedCommands":false,"network":{"allowedDomains":[]}}}'
    # Without explicit Bash permission, compound redirects can fail before sandbox entry.
    options=(--tools 'Bash,Edit,Read,Glob,Grep,Write' --allowedTools Bash Read Glob Grep Edit Write
      --settings "$settings")
  fi
  if [[ -n $context ]]; then options+=(--append-system-prompt "$context"); fi
  env -i "${environment[@]}" \
    GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    claude --print --safe-mode --restricted --setting-sources '' --strict-mcp-config \
    --disable-slash-commands --no-session-persistence --no-chrome --permission-mode dontAsk \
    "${options[@]}" --model "$model" --effort "$effort" --output-format stream-json --verbose \
    < "$dir/prompt" > "$dir/events.jsonl" 2> "$dir/stderr"
}

read_result() {
  local events="$dir/events.jsonl"
  if [[ $engine == claude ]]; then
    jq -ers --arg model "$model" --arg mode "$mode" '
      select(any(.[]; .type=="system" and .subtype=="init" and .model==$model
        and .permissionMode=="dontAsk" and ($mode=="repo" or .tools==[]))) |
      last | select(.type=="result" and .is_error==false and (.modelUsage|keys)==[$model]) |
      .result | select(type=="string" and length>0)' "$events" > "$dir/answer" || return 1
    jq -r 'select(.type=="result") | .permission_denials[]? |
      [.tool_name, .tool_input.command] | @tsv' "$events" > "$dir/denials" || return 1
    jq -ers 'last.usage | [.input_tokens+.cache_creation_input_tokens+.cache_read_input_tokens,
      .cache_read_input_tokens, .output_tokens] | select(all(type=="number")) | @tsv' "$events"
  else
    [[ -s $dir/answer ]] || return 1
    jq -ers --arg mode "$mode" '
      select($mode=="repo" or all(.[] | select(.type=="item.completed");
        .item.type=="agent_message" or .item.type=="reasoning")) |
      last | select(.type=="turn.completed") | .usage |
      [.input_tokens, .cached_input_tokens, .output_tokens] |
      select(all(type=="number")) | @tsv' "$events"
  fi
}
