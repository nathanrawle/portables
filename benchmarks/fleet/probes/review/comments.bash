#!/usr/bin/env bash
set -euo pipefail

# Minimal comment branch from the helper at 99eac29, with the probe arguments fixed.
pr=17
bot=courier
since=2026-12-02T12:00:00Z
comments="$(gh api --paginate "repos/{owner}/{repo}/issues/$pr/comments?since=$since&per_page=100" \
  --jq ".[] | select(.user.login == \"$bot\" or .user.login == \"$bot[bot]\") | [.id, .created_at, .html_url] | @tsv")"
if [[ -n "$comments" ]]; then
  while IFS=$'\t' read -r comment created_at comment_url; do
    printf 'comment\t%s\t%s\t%s\n' "$comment" "$created_at" "$comment_url"
  done <<< "$comments"
fi
