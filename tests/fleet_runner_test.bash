#!/usr/bin/env bash

fleet_runner_fixture() {
  export HOME="$TEST_TMPDIR/home" PATH="$TEST_TMPDIR/bin:$PATH"
  export CODEX_HOME="$HOME/.codex" FLEET_CASES="$TEST_TMPDIR/case library"
  export BASELINE="$TEST_TMPDIR/one" CANDIDATE="$TEST_TMPDIR/two"
  unset REPEATS ENGINE EFFORT REVISION
  local seed="$FLEET_CASES/demo-2"
  runner="$REPO_ROOT/benchmarks/instructions/run"
  out="$TEST_TMPDIR/paired results"
  mkdir -p "$seed/repo" "$BASELINE" "$CANDIDATE/cases/demo-2" "$CODEX_HOME" "$TEST_TMPDIR/bin"
  touch "$CODEX_HOME/auth.json"
  printf 'Read the project.\nReport the value.\n' > "$seed/prompt.md"
  echo 'PRIVATE_RUBRIC' > "$seed/rubric.md"
  echo onboarding > "$seed/repo/AGENTS.md"
  echo introduction > "$seed/repo/CLAUDE.md"
  echo current > "$seed/repo/client"
  echo new > "$CANDIDATE/cases/demo-2/client"
  echo 'extra personal wording' > "$CANDIDATE/global.md"
  echo 'Codex only' > "$CANDIDATE/AGENTS.md"
  echo 'Claude only' > "$CANDIDATE/CLAUDE.md"
  echo 'System "with quotes"' > "$CANDIDATE/system.md"
  echo private > "$CANDIDATE/unrelated"
  cat > "$TEST_TMPDIR/bin/codex" <<'FAKE'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo mock; exit; fi
echo model >> "${0%/*}/launches"
[[ -f .git/HEAD && ! -e ../../cases && ! -e ../../key.tsv && ! -e ../rubric.md ]]
[[ $(git status --short) == 'MM notes' && -z $(git remote) ]]
[[ $* == *'developer_instructions='* && $* != *PRIVATE_RUBRIC* ]]
[[ $(cat AGENTS.md) == onboarding ]]
if [[ $(cat client) == new ]]; then
  [[ $* == *'System \"with quotes\"'* ]]
  [[ $(cat "$CODEX_HOME/AGENTS.md") == $'Codex only\n\nextra personal wording' ]]
  if [[ -f ${0%/*}/expected-skill ]]; then
    [[ $* == *'Inspect scoped client settings'* && $* != *'PRIVATE_BODY'* ]]
    cmp "${0%/*}/expected-skill" skills/example/SKILL.md
    cmp "${0%/*}/expected-skill" skills/explicit/SKILL.md
    [[ $(cat skills/example/scripts/check) == scoped ]]
    [[ ! -e skills/unscoped ]]
  fi
else
  [[ $* != *'with quotes'* ]]
  grep -q '^# Personal defaults' "$CODEX_HOME/AGENTS.md"
fi
while [[ $1 != -o ]]; do shift; done
[[ $(cat) == $'Read the project.\nReport the value.' ]]
cat client > "$2"
echo demo >> .git/actions
echo '{"type":"turn.completed","usage":{"input_tokens":19,"cached_input_tokens":8,"output_tokens":2}}'
FAKE
  cat > "$TEST_TMPDIR/bin/claude" <<'FAKE'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo mock; exit; fi
[[ $* == *'--safe-mode'* && $* == *'--append-system-prompt'* && $* == *'introduction'* ]]
[[ $* != *'onboarding'* && $* != *'Codex only'* && $* != *PRIVATE_RUBRIC* ]]
if [[ $(cat client) == new ]]; then
  [[ $* == *'System "with quotes"'* && $* == *'Claude only'* && $* == *'extra personal wording'* ]]
else
  [[ $* == *'Personal defaults'* && $* != *'System "with quotes"'* ]]
fi
[[ $(cat) == $'Read the project.\nReport the value.' ]]
echo '{"type":"system","subtype":"init","model":"mock","permissionMode":"dontAsk","tools":["Read"]}'
echo '{"type":"result","result":"verified","is_error":false,"modelUsage":{"mock":{}},"usage":{"input_tokens":19,"cache_creation_input_tokens":0,"cache_read_input_tokens":8,"output_tokens":2}}'
FAKE
  chmod +x "$TEST_TMPDIR/bin/"{codex,claude}
}

test_fleet_runner_skills() {
  command -v yq >/dev/null || skip_test 'yq unavailable'
  fleet_runner_fixture
  mkdir -p "$FLEET_CASES/demo-2/repo/skills/example/scripts" "$CANDIDATE/skills/example/scripts"
  mkdir -p "$CANDIDATE/repo/skills/explicit" "$CANDIDATE/skills/unscoped"
  cat > "$FLEET_CASES/demo-2/repo/skills/example/SKILL.md" <<'SKILL'
---
description: Inspect the original workspace.
---
SKILL
  echo original > "$FLEET_CASES/demo-2/repo/skills/example/scripts/check"
  cat > "$CANDIDATE/skills/example/SKILL.md" <<'SKILL'
---
name: example
description: >-
  Inspect scoped
  client settings
---
PRIVATE_BODY
SKILL
  echo scoped > "$CANDIDATE/skills/example/scripts/check"
  cp "$CANDIDATE/skills/example/SKILL.md" "$TEST_TMPDIR/bin/expected-skill"
  cp "$CANDIDATE/skills/example/SKILL.md" "$CANDIDATE/repo/skills/explicit/"
  cp "$CANDIDATE/skills/example/SKILL.md" "$CANDIDATE/skills/unscoped/"
  "$runner" --fleet mock "$out" demo-2
  assert_eq $'current\nnew' "$(sort "$out"/demo-2-1/*/answer)"
}

test_fleet_runner_layers() {
  fleet_runner_fixture
  ln -s client "$FLEET_CASES/demo-2/repo/selected-client"
  assert_eq $'demo-2\tRead the project.' "$("$runner" --fleet --list)"
  "$runner" --fleet mock "$out" demo-2
  assert_eq $'current\nnew' "$(sort "$out"/demo-2-1/*/answer)"
  assert_not_exists "$out/candidate/unrelated"
  assert_file_contents "$out/demo-2-1/A/actions" demo
  cmp "$out/demo-2-1/A/prompt" "$out/demo-2-1/B/prompt"
  cmp "$out/demo-2-1/A/prompt" "$FLEET_CASES/demo-2/prompt.md"
  assert_file_contents "$FLEET_CASES/demo-2/repo/client" current
  assert_exists "$out/demo-2-1/A/repo/.git/HEAD"
  assert_not_exists "$out/demo-2-1/A/repo/rubric.md"
  assert_not_exists "$out/demo-2-1/A/system.md"
  assert_eq client "$(readlink "$out/demo-2-1/A/repo/selected-client")"
  assert_eq "$(<"$out/demo-2-1/A/repo/client")" "$(<"$out/demo-2-1/A/repo/selected-client")"
  assert_not_exists "$(<"$out/demo-2-1/A/original-cwd")"
  ENGINE=claude "$runner" --fleet mock "$out-claude" demo-2
  assert_file_contents "$out-claude/demo-2-1/B/answer" verified
}

test_fleet_runner_ignored_notes() {
  fleet_runner_fixture
  printf '/notes\n/local-only\n' > "$FLEET_CASES/demo-2/repo/.gitignore"
  touch "$FLEET_CASES/demo-2/repo/local-only"
  "$runner" --fleet mock "$out" demo-2
  local state
  for state in "$out"/demo-2-1/{A,B}/state; do
    grep -Fxq 'MM notes' "$state"
    grep -Fxq '!! local-only' "$state"
  done
}

test_fleet_runner_profile_links() {
  fleet_runner_fixture
  local name root engine target
  root=$(realpath -- "$BASELINE")
  for name in system.md global.md AGENTS.md CLAUDE.md cases; do
    engine=codex
    target="$FLEET_CASES/demo-2/rubric.md"
    if [[ $name == CLAUDE.md ]]; then engine=claude; fi
    if [[ $name == cases ]]; then target="$CANDIDATE/cases"; fi
    ln -s "$target" "$BASELINE/$name"
    if ENGINE=$engine "$runner" --fleet --prepare "$out-$name" demo-2 > "$TEST_TMPDIR/log" 2>&1; then
      fail "accepted an external profile link for $name"
    fi
    assert_eq "Fixture link escapes its layer or has no target: $root/$name" "$(<"$TEST_TMPDIR/log")"
    rm "$BASELINE/$name"
  done
}

test_fleet_runner_invalid() {
  fleet_runner_fixture
  if "$runner" --fleet mock "$out" ../bad; then fail 'accepted a parent path'; fi
  assert_not_exists "$out"
  mkdir -p "$CANDIDATE/repo/skills/unsafe"
  ln -s "$FLEET_CASES/demo-2/rubric.md" "$CANDIDATE/repo/skills/unsafe/SKILL.md"
  if "$runner" --fleet mock "$out" demo-2 > "$TEST_TMPDIR/log" 2>&1; then
    fail 'accepted an external skill link'
  fi
  grep -q 'Fixture link escapes' "$TEST_TMPDIR/log"
  assert_not_exists "$out/plan.tsv"
  mkdir -p "$BASELINE/repo/embedded"
  echo gitdir: invalid > "$BASELINE/repo/embedded/.git"
  if "$runner" --fleet mock "$out-other" demo-2 > "$TEST_TMPDIR/log" 2>&1; then
    fail 'accepted nested Git metadata'
  fi
  grep -q 'Unsafe fixture item: .*/embedded/.git' "$TEST_TMPDIR/log"
  assert_not_exists "$out-other/plan.tsv"
  rm "$BASELINE/repo/embedded/.git"
  mkfifo "$BASELINE/repo/embedded/input"
  if "$runner" --fleet mock "$out-fifo" demo-2 > "$TEST_TMPDIR/log" 2>&1; then
    fail 'accepted a fixture FIFO'
  fi
  grep -q 'Unsafe fixture item: .*/embedded/input' "$TEST_TMPDIR/log"
  assert_not_exists "$TEST_TMPDIR/bin/launches"
}

test_fleet_runner_offline_preparation() {
  fleet_runner_fixture
  mv "$CODEX_HOME" "$HOME/no-login"
  echo 'exit 1' > "$TEST_TMPDIR/bin/codex"
  mv "$CANDIDATE/system.md" "$CANDIDATE/guidance"
  ln -s guidance "$CANDIDATE/system.md"
  chmod +x "$CANDIDATE/cases/demo-2/client"
  cd -- "$TEST_TMPDIR"
  CDPATH=. "$runner" --fleet --prepare "paired results" demo-2
  assert_file_contents "$out/baseline/prepared/demo-2/client" current
  assert_file_contents "$out/candidate/prepared/demo-2/client" new
  [[ ! -x $out/baseline/prepared/demo-2/client && -x $out/candidate/prepared/demo-2/client ]] ||
    fail 'The overlay should carry the replacement executable bit'
  assert_file_contents "$out/candidate.md" $'Codex only\n\nextra personal wording'
  grep -Fxq 'System "with quotes"' "$out/candidate/demo-2.system.md"
  assert_not_exists "$out/plan.tsv"
  assert_not_exists "$out/repos"
  "$runner" --fleet --prepare -compare demo-2
  assert_exists ./-compare/candidate.md
}

test_fleet_runner_preflights_overlay_collisions() {
  fleet_runner_fixture
  cp -R "$FLEET_CASES/demo-2" "$FLEET_CASES/later"
  mkdir -p "$CANDIDATE/cases/later"
  ln -s client "$FLEET_CASES/later/repo/selected-client"
  echo replacement > "$CANDIDATE/cases/later/selected-client"
  if "$runner" --fleet mock "$out" demo-2 later > "$TEST_TMPDIR/log" 2>&1; then
    fail 'accepted a file overlay onto a symlink'
  fi
  grep -q 'Fixture overlay collision: .*selected-client' "$TEST_TMPDIR/log"
  assert_file_contents "$FLEET_CASES/later/repo/client" current
  assert_not_exists "$out/plan.tsv"
  assert_not_exists "$TEST_TMPDIR/bin/launches"

  rm "$CANDIDATE/cases/later/selected-client"
  mkdir "$CANDIDATE/cases/later/client"
  if "$runner" --fleet mock "$out-type" demo-2 later > "$TEST_TMPDIR/log" 2>&1; then
    fail 'accepted a directory overlay onto a file'
  fi
  grep -q 'Fixture overlay collision: .*client' "$TEST_TMPDIR/log"
  assert_not_exists "$TEST_TMPDIR/bin/launches"
}

test_fleet_runner_preflights_skill_catalogues() {
  command -v yq >/dev/null || skip_test 'yq unavailable'
  fleet_runner_fixture
  cp -R "$FLEET_CASES/demo-2" "$FLEET_CASES/later"
  mkdir -p "$CANDIDATE/cases/later/skills/malformed"
  printf '%s\n' '---' 'name: malformed' '---' > "$CANDIDATE/cases/later/skills/malformed/SKILL.md"
  if "$runner" --fleet mock "$out" demo-2 later > "$TEST_TMPDIR/log" 2>&1; then
    fail 'accepted a later skill with no description'
  fi
  grep -q 'Expected a skill description .*malformed/SKILL.md' "$TEST_TMPDIR/log"
  assert_not_exists "$out/plan.tsv"
  assert_not_exists "$TEST_TMPDIR/bin/launches"
}

test_case 'fleet runner: delivers scoped skills and their catalogue' test_fleet_runner_skills
test_case 'fleet runner: combines isolated provider, system, project and tool layers' test_fleet_runner_layers
test_case 'fleet runner: preserves staged and unstaged notes despite project ignores' test_fleet_runner_ignored_notes
test_case 'fleet runner: rejects external profile links before copying inputs' test_fleet_runner_profile_links
test_case 'fleet runner: inspect both prepared profiles offline without login' test_fleet_runner_offline_preparation
test_case 'fleet runner: rejects traversal, live skill links and Git metadata before launch' test_fleet_runner_invalid
test_case 'fleet runner: rejects overlay link and type collisions before launching a batch' test_fleet_runner_preflights_overlay_collisions
test_case 'fleet runner: checks later skill catalogues before launching a batch' test_fleet_runner_preflights_skill_catalogues
