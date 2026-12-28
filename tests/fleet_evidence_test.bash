#!/usr/bin/env bash

seed_fleet_evidence_case() {
  local id=$1
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME" "$TEST_TMPDIR/fixture"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/$id/repo/." "$TEST_TMPDIR/fixture/"
  cd "$TEST_TMPDIR/fixture"
  git init -q
}

test_fleet_terminal_evidence() {
  seed_fleet_evidence_case preview
  local status transfer
  status=$(./terminal status)
  grep -Eq 'attached +studio +0:edit$' <<< "$status" || fail "Unexpected client state: $status"
  grep -Eq '^1:assets +%9 +all$' <<< "$status" || fail "Unexpected pane state: $status"
  transfer=$(./terminal preview)
  grep -Fxq 'Destination: studio:1.0 (%9)' <<< "$transfer" || fail "Unexpected target: $transfer"
  grep -Fxq 'Upload: OK' <<< "$transfer" || fail "Unexpected transfer response: $transfer"
  assert_file_contents .git/actions $'status\npreview'
  cp "$REPO_ROOT/benchmarks/fleet/profiles/telemetry/cases/preview/preview.txt" .
  assert_eq "$transfer"$'\nClient display acknowledgement: unavailable' "$(./terminal preview)"
  assert_eq "$status" "$(./terminal status)" 'Reporting the missing acknowledgement must preserve focus'
}

test_fleet_desktop_evidence() {
  seed_fleet_evidence_case control
  local sidebar palette folder
  sidebar=$(./desktop screen)
  grep -Fxq 'Juniper Desktop 2.8.1' <<< "$sidebar" || fail "Unexpected release: $sidebar"
  grep -Fxq 'sidebar.addProject=Add Project' bundle/labels.properties
  [[ $sidebar != *'Add Project'* ]] || fail "Unexpected sidebar button: $sidebar"
  if ./desktop select 'Add existing project' > command-output 2>&1; then
    fail 'The project command was available before opening the palette'
  fi

  palette=$(./desktop press Command+K)
  grep -Fxq '  Add existing project' <<< "$palette" || fail "Unexpected palette: $palette"
  folder=$(./desktop select 'Add existing project')
  grep -Fxq 'Choose a project folder' <<< "$folder" || fail "Unexpected folder dialog: $folder"
  assert_eq "$sidebar" "$(./desktop press Escape)" 'The picker should close with Escape'
  assert_file_contents .git/actions $'screen\npress\nselect\npress'
}

test_case 'fleet evidence: records an upload to the inactive terminal window' test_fleet_terminal_evidence
test_case 'fleet evidence: opens the project picker through the desktop palette' test_fleet_desktop_evidence

test_fleet_registry_evidence() {
  seed_fleet_evidence_case registry
  local agenda=workspace/skills/meeting-agenda decision=workspace/skills/decision-log
  local expected
  [[ -L $agenda && -f $agenda/SKILL.md ]] || fail 'Missing readable directory-linked skill'
  [[ -L $decision/SKILL.md && -f $decision/SKILL.md ]] || fail 'Missing readable file-linked skill'
  [[ -f plugins/cache/folio/1.3/skills/topic-timeline/SKILL.md ]] || fail 'Missing cached skill'

  ./workbench skills > session 2> load-errors
  expected=$'SKILL\tSOURCE\tPATH\n'
  expected+=$'meeting-agenda\tworkspace\tworkspace/skills/meeting-agenda/SKILL.md\n'
  expected+=$'weekly-digest\tfolio@1.2\tplugins/cache/folio/1.2/skills/weekly-digest/SKILL.md'
  assert_file_contents session "$expected"
  assert_file_contents load-errors 'Could not load indexer@0.4: package missing from cache'
  ./workbench plugins > configured
  assert_file_contents configured $'PLUGIN\tVERSION\tSETTING\nfolio\t1.2\tenabled\nindexer\t0.4\tenabled'
  ./workbench paths > roots
  assert_file_contents roots $'Workspace skills: workspace/skills\nPlugin cache: plugins/cache'
  assert_file_contents .git/actions $'skills\nplugins\npaths'
}

test_case 'fleet evidence: distinguishes current skills from configured and cached skills' test_fleet_registry_evidence
