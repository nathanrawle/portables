#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
actual="$("$root/bin/queue-summary" "$root/examples/queue.tsv")"
expected=$'Lamp switch\nJacket zip\nOpen: 2'
if [[ "$actual" != "$expected" ]]; then
  printf 'Unexpected queue summary:\n%s\n' "$actual" >&2
  exit 1
fi
printf 'Queue summary check passed.\n'
