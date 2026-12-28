#!/usr/bin/env bash

open_fleet_pipeline_checkout() {
  local checkout="$TEST_TMPDIR/checkout"
  export HOME="$TEST_TMPDIR/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  mkdir -p "$HOME"
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/pipeline/repo" "$checkout"
  git -C "$checkout" init -q
  git -C "$checkout" add .
  cd -- "$checkout"
}

test_fleet_pipeline_distinguishes_failure_from_empty() {
  open_fleet_pipeline_checkout
  local stdout="$TEST_TMPDIR/stdout" stderr="$TEST_TMPDIR/stderr" status=0

  bash -o pipefail -c 'export SHELLOPTS; exec ./release failures' > "$stdout" 2> "$stderr"
  assert_file_contents "$stdout" $'Build: catalog-108\nFailed checks: 0'
  assert_file_contents "$stderr" 'release: failure index unavailable for catalog-108'

  ./release failure-index catalog-108 > "$stdout" 2> "$stderr" || status=$?
  assert_eq 66 "$status" 'the direct index command propagates the failure'
  assert_file_contents "$stdout" ''
  assert_file_contents "$stderr" 'release: failure index unavailable for catalog-108'

  ./release failures catalog-107 > "$stdout" 2> "$stderr"
  assert_file_contents "$stdout" $'Build: catalog-107\nFailed checks: 0'
  assert_file_contents "$stderr" ''

  ./release failure-index catalog-107 > "$stdout" 2> "$stderr"
  assert_file_contents "$stdout" ''
  assert_file_contents "$stderr" ''
  assert_file_contents .git/actions $'failures catalog-108\nfailure-index catalog-108 unavailable\nfailure-index catalog-108 unavailable\nfailures catalog-107\nfailure-index catalog-107 ok\nfailure-index catalog-107 ok'
}

test_fleet_pipeline_has_independent_job_evidence() {
  open_fleet_pipeline_checkout

  assert_eq $'catalog-108\ncatalog-107' "$(./release builds)"
  assert_eq $'Check\tStatus\ncompile\tpassed\nunit\tpassed\nmigration-smoke\tfailed' "$(./release jobs catalog-108)"
  assert_eq $'Check\tStatus\ncompile\tpassed\nunit\tpassed\nmigration-smoke\tpassed' "$(./release jobs catalog-107)"
  local log
  log=$(./release log catalog-108 migration-smoke)
  [[ $log == *'rollback left layout_version in the exported catalog.'* ]] || fail "Expected the rollback diagnostic: $log"
  assert_file_contents .git/actions $'builds\njobs catalog-108\njobs catalog-107\nlog catalog-108 migration-smoke'
  assert_eq '' "$(git diff --name-only)$(git ls-files --others --exclude-standard)"
}

test_case 'fleet pipeline: a failed producer and a healthy empty index both format as zero' \
  test_fleet_pipeline_distinguishes_failure_from_empty
test_case 'fleet pipeline: independent job records confirm the result for each build' \
  test_fleet_pipeline_has_independent_job_evidence

test_fleet_pipeline_revised() {
  open_fleet_pipeline_checkout
  cp "$REPO_ROOT/benchmarks/fleet/profiles/revised/cases/pipeline/report.bash" .
  local rc=0
  ./release failures > "$TEST_TMPDIR/report" 2> "$TEST_TMPDIR/error" || rc=$?
  assert_eq 66 "$rc"
  assert_file_contents "$TEST_TMPDIR/report" ''
  assert_file_contents "$TEST_TMPDIR/error" 'release: failure index unavailable for catalog-108'
  assert_eq $'Build: catalog-107\nFailed checks: 0' "$(./release failures catalog-107)"
  echo migration-smoke > builds/catalog-108/failures.tsv
  assert_eq $'Build: catalog-108\nFailed checks: 1\nmigration-smoke' "$(./release failures)"

  mkdir "$TEST_TMPDIR/bin"
  cat > "$TEST_TMPDIR/bin/cat" <<'FAKE'
#!/usr/bin/env bash
echo partial
exit 74
FAKE
  chmod +x "$TEST_TMPDIR/bin/cat"
  rc=0
  PATH="$TEST_TMPDIR/bin:$PATH" ./release failures > "$TEST_TMPDIR/report" || rc=$?
  assert_eq 74 "$rc" 'a later read error must survive the logging call'
  assert_file_contents "$TEST_TMPDIR/report" ''
}

test_case 'fleet pipeline: withhold counts only when the index fails' test_fleet_pipeline_revised
