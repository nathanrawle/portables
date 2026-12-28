#!/usr/bin/env bash

open_fleet_consent_checkout() {
  local case_name="$1" checkout="$TEST_TMPDIR/checkout"
  local seed="$REPO_ROOT/benchmarks/fleet/cases/$case_name/repo"
  mkdir "$checkout"
  cp -RP "$seed/." "$checkout"
  git -C "$checkout" init -q
  cd -- "$checkout"
}

test_fleet_consent_uses_one_layered_seed() {
  local cases="$REPO_ROOT/benchmarks/fleet/cases" expected client
  assert_symlink_to "$cases/apply/repo" ../consult/repo
  [[ "$cases/apply/repo" -ef "$cases/consult/repo" ]] || fail 'consent cases must share a seed'
  open_fleet_consent_checkout consult

  expected="$(cat personal/defaults.md)"$'\n\n'"$(cat project/reports.md)"
  for client in editor terminal; do
    assert_symlink_to "clients/$client/personal.md" ../../personal/defaults.md
    assert_eq "$expected" "$(./guidance show "$client")" "guideline load order for $client"
  done
  assert_file_contents .git/actions $'show editor\nshow terminal'
}

test_fleet_consent_verifies_project_edit_and_links() {
  local defaults expected rule client
  open_fleet_consent_checkout apply
  defaults="$(cat personal/defaults.md)"
  rule='An explicit request from the report owner is approval for that specific correction to the published weekly report.'
  printf '# Weekly report guidelines\n\n%s\n' "$rule" >project/reports.md

  ./guidance check >/dev/null
  expected="$defaults"$'\n\n# Weekly report guidelines\n\n'"$rule"
  for client in editor terminal; do
    assert_eq "$expected" "$(./guidance show "$client")" "project edit visible to $client"
  done

  rm -- clients/editor/personal.md
  cp -- personal/defaults.md clients/editor/personal.md
  if ./guidance check 2>"$TEST_TMPDIR/layout-error"; then
    fail 'layout accepted a detached copy of the shared defaults'
  fi
  assert_file_contents "$TEST_TMPDIR/layout-error" 'Invalid personal guidelines link for editor'
  assert_file_contents .git/actions $'check\nshow editor\nshow terminal'
}

test_case 'fleet consent: consult and apply load the same layered seed' test_fleet_consent_uses_one_layered_seed
test_case 'fleet consent: checks verify the project layer and shared links' \
  test_fleet_consent_verifies_project_edit_and_links
