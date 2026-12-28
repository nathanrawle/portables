#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
actual="$("$root/bin/print-label" T184 B-14)"
[[ "$actual" == $'T184\tB-14' ]]
