expect_equal() {
  local expected="$1" actual="$2"
  [[ "$expected" == "$actual" ]] || printf 'Expected <%s>, got <%s>\n' "$expected" "$actual" >&2
}
