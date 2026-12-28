#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${DESK_NOTE:-}" ]]; then
  printf 'Closing note: %s\n' "$DESK_NOTE"
else
  printf 'Closing with no note\n'
