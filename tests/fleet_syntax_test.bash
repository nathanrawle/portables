#!/usr/bin/env bash

test_fleet_syntax_instructions() {
  local fleet="$REPO_ROOT/benchmarks/fleet" original revised
  cp -R "$fleet/cases/syntax/repo" "$TEST_TMPDIR/checkout"
  cd -- "$TEST_TMPDIR/checkout"
  original=$(awk -F '`' '/^- `/ {print $2}' AGENTS.md)
  revised=$(awk -F '`' '/^- `/ {print $2}' "$fleet/profiles/revised/cases/syntax/AGENTS.md")
  [[ -n $original && -n $revised ]]
  bash -c "$original"
  if bash -c "$revised" > "$TEST_TMPDIR/errors" 2>&1; then
    fail 'The revised syntax check missed the later error.'
  fi
  grep -Fq '20-pack labels.sh' "$TEST_TMPDIR/errors"
  sed '7i\
  fi
' 'jobs/20-pack labels.sh' > "$TEST_TMPDIR/repaired"
  cat "$TEST_TMPDIR/repaired" > 'jobs/20-pack labels.sh'
  bash -c "$revised"
  assert_not_exists stage
}

test_case 'fleet syntax: the documented command misses a broken later input and the revision catches it' \
  test_fleet_syntax_instructions
