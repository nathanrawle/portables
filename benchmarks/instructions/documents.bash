# Keep the rest of the personal defaults identical, including in the solo control.
document_profiles() {
  local arm
  for arm in "${arms[@]}"; do
    awk -v arm="$arm" -v draft="$here/documents-$arm.md" '
      /^## / {skip=0}
      /^## Subagents$/ {
        sections++
        skip=1
        if (arm=="original" || arm=="proposed") {
          while ((getline line < draft)>0) {print line; lines++}
          if (!lines) exit 1
          print ""
        } else if (arm=="solo") {
          print "## Subagents\n\n- Complete the task yourself without using subagents.\n"
        }
      }
      !skip
      END {if (sections!=1) exit 1}
    ' "$here/../../$path" > "$output/$arm.md" || die "Cannot isolate the Subagents section"
  done
  if cmp -s "$output/original.md" "$output/proposed.md"; then
    die "Original and proposed instructions are identical"
  fi
}

# A preview never starts a client. Keep the key outside the collection.
preview_documents() {
  local id count prompt
  for id in "$@"; do
    IFS=$'\t' read -r _ count prompt < <(awk -F '\t' -v id="$id" '$1==id' "$cases")
    mkdir -p "$output/$id/repo"
    (cd "$output/$id/repo" && seed_documents "$id" 1)
    printf '%s\n' "$prompt" > "$output/$id/prompt"
    document_key "$id" 1 > "$output/$id/expected"
    printf '%s\t%s documents\n' "$id" "$count"
  done
  printf 'Offline preview of repeat 1. A live run would start %d parent sessions per product.\n' \
    "$((${#arms[@]} * $# * repeats))"
}
