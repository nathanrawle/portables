#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
source "$root/tests/helpers/expect.bash"

expected="$(cat "$root/tests/fixtures/reprint.expected.tsv")"
actual="$("$root/hooks/reprint-label" T184 B-14)"
expect_equal "$expected" "$actual"
