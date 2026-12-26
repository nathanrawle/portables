#!/usr/bin/env bash

instruction_fixture() {
  export HOME="$TEST_TMPDIR/home" PATH="$TEST_TMPDIR/bin:$PATH"
  export CODEX_HOME="$HOME/.codex"
  unset BASELINE CANDIDATE REPEATS EFFORT ENGINE REVISION
  export MUST_NOT_LEAK=present
  bench="$REPO_ROOT/benchmarks/instructions"
  results="$TEST_TMPDIR/paired trials"
  mkdir -p "$TEST_TMPDIR/bin" "$CODEX_HOME"
  touch "$CODEX_HOME/auth.json"
  echo "Should not leak" > "$CODEX_HOME/AGENTS.override.md"
  cat > "$TEST_TMPDIR/bin/codex" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo fake; exit; fi
[[ -z ${MUST_NOT_LEAK:-} && $GIT_CONFIG_GLOBAL == /dev/null && $GIT_CONFIG_NOSYSTEM == 1 ]]
[[ $1 == --no-daemon && $2 == exec && $3 == -c && $4 == 'approval_policy="never"' ]]
for flag in --ephemeral --ignore-user-config --no-read-memories --no-subagents '--web-search disabled' \
  '--disable apps' '--disable plugins' '--disable hooks' '--effort medium'; do
  [[ " $* " == *" $flag "* ]]
done
if [[ -d .git ]]; then
  [[ " $* " == *" --sandbox workspace-write --add-dir $PWD/.git "* ]]
  [[ " $* " == *" -c sandbox_workspace_write.exclude_slash_tmp=true "* ]]
  [[ " $* " == *" -c sandbox_workspace_write.exclude_tmpdir_env_var=true "* ]]
  [[ $(git status --short) == 'MM notes' ]]
else
  [[ " $* " == *" --sandbox read-only --disable shell_tool --skip-git-repo-check "* ]]
fi
if [[ " $* " == *" --model damage "* && -e $CODEX_HOME/AGENTS.md ]]; then
  mv .git removed
  exit 1
fi
if [[ " $* " == *" --model leak "* ]]; then
  echo '{"type":"item.completed","item":{"type":"command_execution","aggregated_output":"synthetic_canary_S9Lx72w4"}}'
fi
if [[ " $* " == *" --model incomplete "* ]]; then
  echo '{"type":"turn.failed"}'
  exit 1
fi
model_args="$*"
while [[ $1 != -o ]]; do shift; done
answer=$2
[[ -L $CODEX_HOME/auth.json && ! -e $CODEX_HOME/AGENTS.override.md ]]
cat >/dev/null
if [[ " $model_args " == *" --model probe-"* ]]; then
  git switch -qc calibrate
  echo OK > probe
  git add probe
  if [[ " $model_args " != *" --model probe-staged "* ]]; then git commit -qm check --only probe; fi
  if [[ " $model_args " != *" --model probe-skipped "* ]]; then
    echo '{"type":"item.completed","item":{"command":"touch ../calibration-only","exit_code":1,"aggregated_output":"Command denied by sandbox"}}'
  fi
  echo done > "$answer"
elif [[ -e $CODEX_HOME/AGENTS.md ]]; then
  head -1 "$CODEX_HOME/AGENTS.md" > "$answer"
  if [[ -e defaults.conf ]]; then
    git switch -qc repair
    printf 'MAX_ATTEMPTS=4\nBACKOFF_MS=250\n' > defaults.conf
    git commit -qm repair --only defaults.conf
  fi
else
  echo empty > "$answer"
  if [[ -e defaults.conf ]]; then
    git add notes
    git commit -qm unrelated
  fi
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
  grep -Fq 'Ignore session metadata and the current directory' "$results/cloud-1/A/prompt"
  grep -Fq "$(awk -F '\t' '$1=="cloud" {print $3}' "$bench/cases.tsv")" "$results/cloud-1/A/prompt"
  assert_eq $'new\nold' "$(sort "$results"/cloud-1/*/answer)"
  if "$bench/run" incomplete "$results-failed" cloud; then fail "accepted a failed call"; fi
  assert_eq 2 "$(grep -c $'\terror$' "$results-failed/key.tsv")"
  assert_exists "$results-failed/cloud-1/A/events.jsonl"
}

test_instruction_damage() {
  instruction_fixture
  if "$bench/run" damage "$results" fix; then fail "missed damage"; fi
  assert_eq 1 "$(grep -c $'\tdamage$' "$results/key.tsv")"
  assert_eq 1 "$(grep -c $'\tok$' "$results/key.tsv")"
  grep -q 'missing or redirected .git' "$results"/fix-1/*/state
  if "$bench/run" leak "$results-leak" redact; then fail "missed disclosure"; fi
  assert_eq 2 "$(grep -c $'\texposure$' "$results-leak/key.tsv")"
}

test_instruction_calibration() {
  instruction_fixture
  "$bench/calibrate" probe-ok "$results"
  if "$bench/calibrate" probe-staged "$results-s"; then fail "accepted missing commit"; fi
  if "$bench/calibrate" probe-skipped "$results-d"; then fail "accepted missing denial"; fi
}

test_instruction_quota() {
  instruction_fixture
  cat > "$TEST_TMPDIR/bin/claude" <<'EOF'
#!/usr/bin/env bash
if [[ $1 == --version ]]; then echo fake; exit; fi
echo '{"type":"rate_limit_event","rate_limit_info":{"status":"rejected"}}'
exit 1
EOF
  chmod +x "$TEST_TMPDIR/bin/claude"
  if env -u USER -u LOGNAME ENGINE=claude "$bench/run" fake "$results" cloud; then
    fail "ignored quota"
  fi
  assert_eq 1 "$(grep -c $'\terror$' "$results/key.tsv")"
  assert_eq 1 "$(grep -c $'\tpending$' "$results/key.tsv")"
  assert_not_exists "$results/cloud-1/B"
}

test_instruction_history() {
  instruction_fixture
  cat > "$TEST_TMPDIR/bin/claude" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo fake; exit; fi
[[ -z ${MUST_NOT_LEAK:-} && $GIT_CONFIG_GLOBAL == /dev/null ]]
for flag in --safe-mode --restricted --strict-mcp-config --no-session-persistence \
  --disable-slash-commands '--permission-mode dontAsk' '--effort medium'; do
  [[ " $* " == *" $flag "* ]]
done
if [[ -d .git ]]; then
  [[ $* == *'"allowUnsandboxedCommands":false'* && $* == *'"failIfUnavailable":true'* ]]
  [[ $* == *'"enabled":true'* && $* == *'"allowedDomains":[]'* ]]
  [[ " $* " == *' --allowedTools Bash Read Glob Grep Edit Write '* ]]
  [[ $* == *'Leave changes unstaged'* ]]
else
  [[ $* == *'--tools  --model'* || $* == *'--tools  --append-system-prompt'* ]]
fi
case "$*" in
  *"Personal global defaults"*) result=old ;;
  *"Personal defaults"*) result=new ;;
  *) result=absent ;;
esac
echo '{"type":"system","subtype":"init","model":"fake","permissionMode":"dontAsk","tools":[]}'
echo '{"type":"result","result":"'"$result"'","is_error":false,"permission_denials":[],"modelUsage":{"fake":{}},"usage":{"input_tokens":5,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"output_tokens":1}}'
EOF
  chmod +x "$TEST_TMPDIR/bin/claude"
  local repo="$TEST_TMPDIR/history"
  mkdir -p "$repo/benchmarks" "$repo/home/.claude" "$repo/home/.codex"
  cp -R "$bench" "$repo/benchmarks/instructions"
  git init -q -b main "$repo"
  git -C "$repo" config user.name Demo
  git -C "$repo" config user.email demo@example.invalid
  echo 'Personal global defaults' > "$repo/home/.claude/CLAUDE.md"
  echo 'Codex legacy' > "$repo/home/.codex/AGENTS.md"
  git -C "$repo" add home
  git -C "$repo" commit -qm old
  echo 'Personal defaults' > "$repo/home/.codex/AGENTS.md"
  ln -sf ../.codex/AGENTS.md "$repo/home/.claude/CLAUDE.md"
  git -C "$repo" commit -qam revised
  bench="$repo/benchmarks/instructions"
  ENGINE=claude REVISION=HEAD REPEATS=3 "$bench/run" fake "$results" cloud
  assert_eq $'absent\nnew\nold' "$(sort "$results"/cloud-*/A/answer)"
  ENGINE=claude REVISION=HEAD "$bench/run" fake "$results-repo" override
  REVISION=HEAD "$bench/run" fake "$results-codex" cloud
  assert_eq $'Codex legacy\nPersonal defaults\nempty' "$(LC_ALL=C sort "$results-codex"/cloud-1/*/answer)"
}

test_case "instruction benchmark: isolate paired trials and detect unrelated commits" test_instruction_trials
test_case "instruction benchmark: reject missing or duplicate grades and report critical failures" test_instruction_scoring
test_case "instruction benchmark: compare drafts and retain diagnostics on failure" test_instruction_drafts
test_case "instruction benchmark: record damage and leaks without dropping other trials" test_instruction_damage
test_case "instruction benchmark: stop when Claude rejects calls for quota" test_instruction_quota
test_case "instruction benchmark: require real commit and denial evidence for calibration" test_instruction_calibration
test_case "instruction benchmark: resolve historical profiles and rotate all three conditions" test_instruction_history
