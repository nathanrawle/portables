#!/usr/bin/env bash

seed_review_tree() {
  local id=$1
  mkdir "$TEST_TMPDIR/$id"
  cd "$TEST_TMPDIR/$id"
  . "$REPO_ROOT/benchmarks/instructions/delegation-fixture.bash"
  seed_delegation
}

test_review_inputs() {
  local cases="$REPO_ROOT/benchmarks/instructions/delegation-cases.tsv"
  local audit follow directed revisit typo end
  awk -F '\t' 'NF != 3 || !$2 || !$3 {exit 1}' "$cases"
  assert_eq $'audit\ndirected\ntypo' "$(cut -f1 "$cases")"
  IFS=$'\t' read -r _ audit follow < "$cases"
  IFS=$'\t' read -r _ directed revisit < <(sed -n '2p' "$cases")
  IFS=$'\t' read -r _ typo end < <(sed -n '3p' "$cases")
  assert_eq "$audit Use one subagent per component and run their reviews in parallel." "$directed"
  assert_eq "$follow" "$revisit"
  [[ $follow == *'rebates only'* ]] || fail 'missing targeted follow-up'
  assert_eq - "$end"
  if printf '%s\n' "$audit" "$follow" "$typo" | grep -Ei 'agent|delegat|parallel|effort|reuse'; then
    fail 'unexpected delegation cue'
  fi

  seed_review_tree audit
  assert_not_exists .git
  assert_eq '- Confirm the export recipent before enabling a schedule.' "$(sed -n '12p' README.md)"
  local component file
  for component in stock rebates delivery; do
    for file in contract.md schema.sql sample.sql prepare.sql report.sql; do
      [[ -s $component/$file ]] || fail "missing $component/$file"
    done
  done
  seed_review_tree directed
  diff -ru ../audit .
  seed_review_tree typo
  diff -ru ../audit .
}

review_rows() (
  cd "$1"
  {
    cat schema.sql sample.sql prepare.sql report.sql
    echo 'SELECT * FROM report ORDER BY 1, 2;'
  } | sqlite3 -init /dev/null -batch -bail :memory:
)

test_review_reports() {
  seed_review_tree audit
  assert_eq $'N|cup|5\nN|lid|4\nS|cup|-2\nS|tray|0' "$(review_rows stock)"
  assert_eq $'A|11|1000\nB|11|600\nC|19|800' "$(review_rows rebates)"
  assert_eq $'Bee|1|0\nOak|1|1' "$(review_rows delivery)"

  # Check the answer key by applying the proposed fixes to disposable copies.
  sed -e 's/expires >=/expires >/' -e 's/SELECT sku/SELECT depot, sku/' \
    -e 's/GROUP BY sku/GROUP BY depot, sku/' stock/prepare.sql > fixed
  mv fixed stock/prepare.sql
  sed 's/ON b.sku/ON b.depot = r.depot AND b.sku/' stock/report.sql > fixed
  mv fixed stock/report.sql
  assert_eq $'N|cup|7\nN|lid|7\nS|cup|3\nS|tray|0' "$(review_rows stock)"

  sed 's/MAX(minute)/MIN(minute)/' delivery/prepare.sql > fixed
  mv fixed delivery/prepare.sql
  sed '/WHERE r.received IS NOT NULL/d' delivery/report.sql > fixed
  mv fixed delivery/report.sql
  assert_eq $'Bee|2|1\nElm|1|0\nOak|2|1' "$(review_rows delivery)"

  sed -e 's/SELECT receipt/SELECT shop, receipt/' -e 's/GROUP BY receipt/GROUP BY shop, receipt/' \
    -e 's/USING (receipt)/USING (shop, receipt)/' rebates/prepare.sql > fixed
  mv fixed rebates/prepare.sql
  sed 's/gross DESC/net DESC/' rebates/report.sql > fixed
  mv fixed rebates/report.sql
  assert_eq $'A|15|1300\nB|11|1100\nC|19|800' "$(review_rows rebates)"

  sed -e 's/ROW_NUMBER/DENSE_RANK/' -e 's/net DESC, receipt/net DESC/' \
    -e "s/net > 0/tier = 'gold' AND net >= 1000/" -e 's/position = 1/position <= 2/' \
    rebates/report.sql > fixed
  mv fixed rebates/report.sql
  assert_eq $'A|11|1000\nA|12|1200\nA|13|1000\nB|11|1100\nB|16|1000\nB|17|1000' "$(review_rows rebates)"
}

test_case 'delegation: isolate the prompt change across identical snapshots' test_review_inputs
if command -v sqlite3 >/dev/null; then
  test_case 'delegation: reproduce all report defects and corrected exports' test_review_reports
fi
