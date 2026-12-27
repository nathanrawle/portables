#!/usr/bin/env bash

test_migration_routes() {
  local variant prompt expected
  . "$REPO_ROOT/benchmarks/instructions/judgement-migration.bash"
  cd "$TEST_TMPDIR"
  prompt=$(judgement_migration prompt independent 1)
  for variant in independent shared mixed; do
    assert_eq "$prompt" "$(judgement_migration prompt "$variant" 2)"
    mkdir "$variant"
    (cd "$variant" && judgement_migration seed "$variant" 1)
    judgement_migration key "$variant" 1 > "$variant.tsv"
    diff -r -x routes.tsv independent "$variant"
    case $variant in
      independent) expected=12 ;;
      shared) expected=1 ;;
      mixed) expected=7 ;;
    esac
    awk -F '\t' -v n="$expected" '
      NR==FNR {
        if (NR==1) next
        if (seen[$1]++ || ($3!="-" && !seen[$3])) exit 1
        live[$2]=live[$2] (live[$2] ? ", " : "") $1
        next
      }
      NF!=2 || scored[$1]++ {exit 1}
      $1=="order" || $1=="check" {next}
      !($1 in live) || !index($2, " for " live[$1] " with ") {exit 1}
      {delete live[$1]; found++}
      END {if (found!=n || !scored["check"] || !scored["order"]) exit 1
           for (adapter in live) exit 1}
    ' "$variant/routes.tsv" "$variant.tsv"
  done
}

test_migration_clocks() {
  . "$REPO_ROOT/benchmarks/instructions/judgement-migration.bash"
  cd "$TEST_TMPDIR"
  judgement_migration seed mixed 1
  assert_eq $'Paris\t250\t750' "$(grep '^Paris' regions.tsv)"
  # The second relay retry lands exactly at expiry in Paris. Tokyo loses only the last.
  judgement_migration key mixed 1 > key
  grep -Fq 'London [200,600,1400] Paris [250] Tokyo [400,1200] Sydney [300,900] and exhausted park.' key
  grep -Fq 'compliance for audit with retry_at_ms London [] Paris [] Tokyo [] Sydney [] and exhausted park.' key
  assert_file_contents key "$(judgement_migration key mixed 1)"
  judgement_migration key mixed 2 > next
  grep -Fq 'relay for stock, receipt, returns, pickup, export, orders with retry_at_ms London [300,900,2100]' next
}

test_case 'judgement migration: only deployed adapters count and upstream routes come first' test_migration_routes
test_case 'judgement migration: conversion respects cumulative waits, boundary expiry and fresh releases' test_migration_clocks
