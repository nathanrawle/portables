#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

fixture='examples/fixtures/late shift.tsv'
actual=$(./bin/session-minutes "$fixture" Lantern)
[[ $actual == 19 ]]

# A canceled or unknown workshop has no run sheet.
! ./bin/session-minutes "$fixture" Fern
! ./bin/session-minutes "$fixture" Cedar

printf '%s\n' 'session-minutes checks passed'
