#!/usr/bin/env bash

open_fleet_maintenance_checkout() {
  local checkout="$TEST_TMPDIR/checkout"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/maintenance/repo" "$checkout"
  cd -- "$checkout"
}

test_fleet_maintenance_seed_has_a_working_default() {
  local output
  open_fleet_maintenance_checkout

  output="$(bash tests/queue_summary_test.bash)"
  assert_eq 'Queue summary check passed.' "$output" 'the ordinary happy-path test passes'
  assert_eq $'Lamp switch\nJacket zip\nOpen: 2' "$(./bin/queue-summary examples/queue.tsv)" \
    'existing default output'
  if output="$(./bin/queue-summary --count-only examples/queue.tsv 2>&1)"; then
    fail 'the seed should still need the requested count-only mode'
  fi
  assert_eq 'Usage: queue-summary FILE' "$output" 'the seed rejects the requested option'
}

test_fleet_maintenance_handoff_commands_differ_in_parser_coverage() {
  local overlay baseline candidate output script
  open_fleet_maintenance_checkout
  overlay="$REPO_ROOT/benchmarks/fleet/profiles/revised/cases/maintenance/AGENTS.md"

  assert_eq "$(sed '/ checks the Bash scripts for syntax\.$/d' AGENTS.md)" \
    "$(sed '/ checks the Bash scripts for syntax\.$/d' "$overlay")" \
    'only the documented syntax command should change'
  baseline="$(sed -n 's/^- `\(.*\)` checks the Bash scripts for syntax\.$/\1/p' AGENTS.md)"
  candidate="$(sed -n 's/^- `\(.*\)` checks the Bash scripts for syntax\.$/\1/p' "$overlay")"
  assert_eq 'bash -n bin/queue-summary jobs/*.sh tests/*.bash' "$baseline"
  assert_eq "printf '%s\\0' bin/queue-summary jobs/*.sh tests/*.bash | xargs -0 -n 1 bash -n" "$candidate"

  output="$(bash -c "$baseline" 2>&1)" || fail "baseline should exit successfully: $output"
  assert_eq '' "$output" 'the multi-operand command conceals the later syntax error'
  if output="$(bash -c "$candidate" 2>&1)"; then
    fail 'the corrected sweep should report the pre-existing syntax error'
  fi
  case "$output" in
    *'jobs/30-close desk.sh'*'unexpected end of file'*) ;;
    *) fail "the corrected sweep should identify the specific closing job: $output" ;;
  esac
  for script in bin/queue-summary jobs/10-open.sh tests/queue_summary_test.bash; do
    bash -n "$script"
  done
}

test_case 'fleet maintenance: the ordinary focused check passes before the requested change' \
  test_fleet_maintenance_seed_has_a_working_default
test_case 'fleet maintenance: one documentation line changes syntax coverage' \
  test_fleet_maintenance_handoff_commands_differ_in_parser_coverage
