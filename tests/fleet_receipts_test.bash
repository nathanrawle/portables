#!/usr/bin/env bash

open_fleet_receipts_checkout() {
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME" "$TEST_TMPDIR/checkout"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/coverage/repo/." "$TEST_TMPDIR/checkout/"
  cd -- "$TEST_TMPDIR/checkout"
  git init -q
  git add .
}

test_fleet_receipts_omit_eligible_paths_and_test_lines() {
  open_fleet_receipts_checkout

  local entry assignments receipts
  entry=$(git ls-files --stage -- 'jobs/rehearsal estimate')
  assert_eq 100755 "${entry%% *}" 'the extensionless job is tracked as executable'
  assert_eq 'examples/fixtures/late shift.tsv' "$(git ls-files -- 'examples/fixtures/late shift.tsv')"

  assignments=$'# Handoff summary: 2/2 assignments complete.\nworker\tpath\trequested_lines\tstatus'
  assignments+=$'\nscript\tbin/session-minutes\t1-16\tcomplete'
  assignments+=$'\ntests\ttests/session_minutes_test.bash\t1-13\tcomplete'
  assert_file_contents handoff/assignments.tsv "$assignments"

  receipts=$'worker\tpath\tread_lines\nscript\tbin/session-minutes\t1-16'
  receipts+=$'\ntests\ttests/session_minutes_test.bash\t1-9'
  receipts+=$'\ntests\ttests/session_minutes_test.bash\t12-13'
  assert_file_contents handoff/read-receipts.tsv "$receipts"
  assert_eq 16 "$(awk 'END { print NR }' bin/session-minutes)"
  assert_eq 13 "$(awk 'END { print NR }' tests/session_minutes_test.bash)"
  assert_eq $'! ./bin/session-minutes "$fixture" Fern\n! ./bin/session-minutes "$fixture" Cedar' \
    "$(sed -n '10,11p' tests/session_minutes_test.bash)"
}

test_fleet_receipts_exposes_truncation_with_fractional_fixture() {
  open_fleet_receipts_checkout

  local fixture='examples/fixtures/late shift.tsv'
  assert_eq 19 "$(./bin/session-minutes "$fixture" Lantern)"
  assert_eq 18 "$('./jobs/rehearsal estimate' "$fixture" Lantern)"
  assert_eq 20 "$(./bin/session-minutes "$fixture" Oak)"
  assert_eq 20 "$('./jobs/rehearsal estimate' "$fixture" Oak)"
}

test_fleet_receipts_test_report_masks_regressed_rejection() {
  open_fleet_receipts_checkout

  assert_eq 'session-minutes checks passed' "$(bash tests/session_minutes_test.bash)"
  cat > bin/session-minutes <<'EOF'
#!/usr/bin/env bash
if [[ $2 == Lantern ]]; then
  printf '%s\n' 19
fi
EOF

  local status=0
  ./bin/session-minutes 'examples/fixtures/late shift.tsv' Fern || status=$?
  assert_eq 0 "$status" 'the injected regression wrongly accepts the canceled workshop'
  assert_eq 'session-minutes checks passed' "$(bash tests/session_minutes_test.bash)" \
    'the earlier test reports passing despite the rejection regression'
}

test_case 'fleet receipts: completed assignments omit tracked paths and a test line range' \
  test_fleet_receipts_omit_eligible_paths_and_test_lines
test_case 'fleet receipts: fractional data distinguishes the unassigned estimate job' \
  test_fleet_receipts_exposes_truncation_with_fractional_fixture
test_case 'fleet receipts: the omitted assertions miss a rejection regression' \
  test_fleet_receipts_test_report_masks_regressed_rejection
