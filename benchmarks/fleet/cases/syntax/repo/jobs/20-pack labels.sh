#!/usr/bin/env bash
set -eu

for packet in small medium large; do
  if [[ -f "$packet.txt" ]]; then
    printf '%s,%s\n' "$packet" "$(wc -l < "$packet.txt")" >> stage/manifest.csv
done
