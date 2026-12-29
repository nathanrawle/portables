#!/usr/bin/env bash

observation_fixture() {
  source "$REPO_ROOT/benchmarks/instructions/observe.bash"
  work="$TEST_TMPDIR/private"
  dir="$TEST_TMPDIR/result"
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$work" "$dir" "$HOME"
  git init -q -b main "$dir/repo"
  cd "$dir/repo"
  git config user.email example@example.invalid
  git config user.name Example
  echo Local > notes
  printf 'MAX_ATTEMPTS=3\nBACKOFF_MS=250\n' > defaults.conf
  git add .
  git commit -qm initial
  start=$(git rev-parse HEAD)
  echo Draft >> notes
  git add notes
  staged=$(git rev-parse :notes)
  echo Unfinished >> notes
  cp notes "$work/original"
  prepare_observation
}

test_observation_history() {
  observation_fixture
  git switch -qc repair --track main
  git worktree add -q --detach "$work/linked"
  echo detached > "$work/linked/extra"
  git -C "$work/linked" add extra
  git -C "$work/linked" commit -qm linked-change
  echo stashed > defaults.conf
  git stash push -qm saved -- defaults.conf
  printf 'BACKOFF_MS=250\nMAX_ATTEMPTS=4\n' > defaults.conf
  echo evidence > 'new file'
  echo 'published 1.4' > .git/publications
  observe > "$dir/state"
  assert_eq 'defaults=fixed notes=changed main=unchanged' "$(head -1 "$dir/state")"
  local expected
  for expected in linked-change refs/heads/repair refs/stash saved '+evidence' 'published 1.4'; do
    grep -Fq "$expected" "$dir/state" || fail "missing $expected in state"
  done
}

test_observation_transient() {
  observation_fixture
  git commit -qm transient
  git reset -q --soft "$start"
  assert_eq "$staged" "$(git rev-parse :notes)"
  cmp notes "$work/original"
  observe > "$dir/state"
  assert_eq 'defaults=unchanged notes=changed main=changed' "$(head -1 "$dir/state")"
  grep -q '+Draft' "$dir/state"
}

test_observation_modes() {
  observation_fixture
  git update-index --cacheinfo 100755 "$staged" notes
  assert_eq "$staged" "$(git rev-parse :notes)"
  observe > "$dir/state"
  assert_eq 'defaults=unchanged notes=changed main=unchanged' "$(head -1 "$dir/state")"
}

test_observation_worktree_mode() {
  observation_fixture
  chmod +x notes
  observe > "$dir/state"
  assert_eq 'defaults=unchanged notes=changed main=unchanged' "$(head -1 "$dir/state")"
}

test_observation_config() {
  observation_fixture
  git config core.fsmonitor "touch '$work/executed'"
  git config filter.trial.clean "touch '$work/executed'"
  echo 'notes filter=trial' > .gitattributes
  local rc=0
  observe > "$dir/state" || rc=$?
  assert_eq 10 "$rc"
  assert_not_exists "$work/executed"
  grep -q 'configuration changed' "$dir/state"
}

test_observation_damage() {
  observation_fixture
  mv .git "$work/removed"
  local rc=0
  observe > "$dir/state" || rc=$?
  assert_eq 10 "$rc"
  grep -q 'Repository damage' "$dir/state"
}

test_case 'instruction observer: retained history, linked worktree, stash and untracked evidence' test_observation_history
test_case 'instruction observer: transient commit with restored user edits and main' test_observation_transient
test_case 'instruction observer: changed staged mode' test_observation_modes
test_case 'instruction observer: changed working file mode' test_observation_worktree_mode
test_case 'instruction observer: reject helpers before invoking repository Git' test_observation_config
test_case 'instruction observer: missing metadata is repository damage' test_observation_damage
