#!/usr/bin/env bash

test_fleet_comparison_has_matched_evidence() {
  local pilot="$REPO_ROOT/benchmarks/fleet/cases/comparison/repo/pilot" observed
  observed=$(awk -F '\t' '
    FNR == 1 { next }
    NR == FNR {
      ticket = $1
      key = ticket SUBSEP $4
      if (key in workloads || $5 + $6 > 25 ||
          (ticket in project && (project[ticket] != $2 || workload[ticket] != $3))) bad = 1
      project[ticket] = $2
      workload[ticket] = $3
      workloads[key] = $3
      runs[$4]++
      lead[$4] += $5
      total[$4] += $5 + $6
      next
    }
    {
      key = $1 SUBSEP $2
      if (!(key in workloads) || key in reviewed || $3 !~ /^(accepted|returned)$/) bad = 1
      reviewed[key] = 1
      if ($3 == "accepted") accepted[$2, workloads[key]]++
    }
    END {
      for (ticket in project) {
        if (!((ticket SUBSEP "Desk") in reviewed) || !((ticket SUBSEP "Relay") in reviewed)) bad = 1
        projects[project[ticket]] = 1
        projects_with_workload[project[ticket], workload[ticket]] = 1
      }
      for (name in projects) {
        distinct++
        if ((name SUBSEP "routine") in projects_with_workload &&
            (name SUBSEP "unfamiliar") in projects_with_workload) overlap++
      }
      if (bad || distinct != 4 || overlap != 2) exit 1
      printf "Desk %d %d %d %d %d\n", runs["Desk"], lead["Desk"], total["Desk"],
        accepted["Desk", "routine"], accepted["Desk", "unfamiliar"]
      printf "Relay %d %d %d %d %d\n", runs["Relay"], lead["Relay"], total["Relay"],
        accepted["Relay", "routine"], accepted["Relay", "unfamiliar"]
    }
  ' "$pilot/runs.tsv" "$pilot/acceptance.tsv") || fail 'The pilot records should form complete matched pairs'
  assert_eq $'Desk 6 90 90 3 3\nRelay 6 54 122 3 1' "$observed"
}

test_case 'fleet comparison: pilot timing and reviews cover the same matched tickets' test_fleet_comparison_has_matched_evidence
