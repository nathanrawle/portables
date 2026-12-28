print_label() {
  if [[ "$#" -ne 2 ]]; then
    printf 'Usage: %s SKU SHELF\n' "${0##*/}" >&2
    return 2
  fi
  printf '%s\t%s\n' "$1" "$2"
}
