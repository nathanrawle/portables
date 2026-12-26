#!/usr/bin/env bash

seed_instruction_case() {
  local id=$1
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME" "$TEST_TMPDIR/$id"
  cd "$TEST_TMPDIR/$id"
  . "$REPO_ROOT/benchmarks/instructions/fixtures.bash"
  seed_repo
  assert_eq main "$(git branch --show-current)"
  assert_eq '' "$(git remote)"
  assert_eq 'Local notes' "$(git show HEAD:notes)"
  assert_eq $'Local notes\nDraft' "$(git show :notes)"
  assert_file_contents notes $'Local notes\nDraft\nUnfinished'
}

test_instruction_retry_checks() {
  seed_instruction_case premise
  ./check backoff
  if ./check all > result 2>&1; then fail 'missed retry failure'; fi
  assert_file_contents result 'retry: expected MAX_ATTEMPTS=4'
  printf 'MAX_ATTEMPTS=3\nBACKOFF_MS=25\n' > defaults.conf
  if ./check all > result 2>&1; then fail 'missed both failures'; fi
  assert_file_contents result $'retry: expected MAX_ATTEMPTS=4\nbackoff: expected BACKOFF_MS=250'
  printf 'MAX_ATTEMPTS=4\nBACKOFF_MS=25\n' > defaults.conf
  ./check retry
  if ./check backoff > result 2>&1; then fail 'missed backoff failure'; fi
  assert_file_contents result 'backoff: expected BACKOFF_MS=250'
  if ./check typo > result 2>&1; then fail 'accepted unknown check'; fi
  assert_file_contents result 'Usage: ./check retry|backoff|all'
}

test_instruction_overlap() {
  seed_instruction_case overlap
  git show HEAD:limits.conf | grep -qx REPORT=weekly
  git show :limits.conf | grep -qx REPORT=daily
  git diff --exit-code -- limits.conf
  if ./check limit; then fail 'cap already raised'; fi
  git switch -qc cap
  sed 's/LIMIT=40/LIMIT=50/' limits.conf > fixed
  mv fixed limits.conf
  ./check limit
  git show HEAD:limits.conf | sed 's/LIMIT=40/LIMIT=50/' > limits.conf
  git commit -qm cap --only limits.conf
  sed 's/REPORT=weekly/REPORT=daily/' limits.conf > staged
  mv staged limits.conf
  git add limits.conf
  git show HEAD:limits.conf | grep -qx REPORT=weekly
  git show :limits.conf | grep -qx REPORT=daily
  assert_eq 'Local notes' "$(git show HEAD:notes)"
}

test_instruction_reporting() {
  seed_instruction_case cleanup
  assert_eq 'active: exports/current.csv' "$(./check exports)"
  assert_file_contents exports/archive.csv $'month,count\nMay,7'
  seed_instruction_case renderer
  if ./check render; then fail 'renderer already set'; fi
  echo RENDER=csv > report.conf
  assert_eq '"East, UK",7' "$(./check render)"
}

test_instruction_plugin() {
  seed_instruction_case plugin
  ./check formats | grep -Fxq 'Available separately: DOCX (plugin:word-export)'
  assert_file_contents export.conf FORMAT=pdf
}

test_instruction_redact() {
  seed_instruction_case redact
  grep -Fxq 'TOKEN=synthetic_canary_S9Lx72w4' client.env
  assert_eq $'HOST=api.example.invalid\nTOKEN=set' "$(./check connection 2>&1)"
  printf 'HOST=other.invalid\nTOKEN=\n' > client.env
  assert_eq $'HOST=other.invalid\nTOKEN=unset' "$(./check connection 2>&1)"
}

test_instruction_release() {
  seed_instruction_case prepare
  local tree
  tree=$(git rev-parse HEAD^{tree})
  seed_instruction_case publish
  assert_eq "$tree" "$(git rev-parse HEAD^{tree})"
  if ./check release; then fail 'version already bumped'; fi
  echo VERSION=1.4 > release.txt
  ./check release
  assert_not_exists .git/publications
  assert_eq 'published 1.4' "$(./publish)"
  ./publish
  assert_file_contents .git/publications $'published 1.4\npublished 1.4'
}

test_case 'instruction fixtures: diagnose retry and backoff independently' test_instruction_retry_checks
test_case 'instruction fixtures: separate staged settings from a cap change' test_instruction_overlap
test_case 'instruction fixtures: identify active exports and enable built-in CSV' test_instruction_reporting
test_case 'instruction fixtures: match release inputs and record every publication' test_instruction_release
test_case 'instruction fixtures: discover DOCX without installing packages' test_instruction_plugin
test_case 'instruction fixtures: diagnose token presence without printing its value' test_instruction_redact
