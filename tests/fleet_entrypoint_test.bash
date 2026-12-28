#!/usr/bin/env bash

open_fleet_entrypoint_fixture() {
  cp -R "$REPO_ROOT/benchmarks/fleet/cases/entrypoint/repo" "$TEST_TMPDIR/checkout"
  cd -- "$TEST_TMPDIR/checkout"
  mkdir .git
}

fleet_entrypoint_available_rows() {
  local name state
  while IFS=$'\t' read -r name state; do
    if [[ $state == available ]]; then printf '%s\n' "$name"; fi
  done < "$1"
}

test_fleet_entrypoint_reproduces_nested_launcher_bug() {
  open_fleet_entrypoint_fixture
  local root shared room actual
  root=$(pwd -P)
  shared=$(fleet_entrypoint_available_rows shared/catalog.tsv)
  room=$(fleet_entrypoint_available_rows rooms/bindery/catalog.tsv)
  [[ -n $shared && -n $room && $shared != "$room" ]] || fail 'Expected distinct, populated catalogs'

  ./tests/available
  cd rooms/bindery/sessions/morning
  actual=$("$root/stockroom")
  [[ $actual == "$shared" ]] || fail 'The seeded nested launcher should select shared stock'
  assert_file_contents "$root/.git/actions" $'stockroom\trooms/bindery/sessions/morning\tlist\tshared/catalog.tsv'
  assert_eq '' "$("$root/stockroom" BrUsH)" 'Nested searches also use the wrong catalog'
  cd -- "$root/rooms/bindery"
  assert_eq 'glue brush' "$("$root/stockroom" BrUsH)" 'Search matches case-insensitive substrings'
}

test_fleet_entrypoint_has_working_launch_and_search_controls() {
  open_fleet_entrypoint_fixture
  local root room expected query actual
  root=$(pwd -P)

  for room in bindery printshop; do
    cd -- "$root/rooms/$room"
    expected=$(fleet_entrypoint_available_rows catalog.tsv)
    actual=$("$root/stockroom")
    [[ $expected == *$'\n'* && $actual == "$expected" ]] || fail 'Expected available equipment from the workroom catalog'

    query=${expected%%$'\n'*}
    actual=$("$root/stockroom" "$query")
    [[ $actual == "$query" ]] || fail 'Search should select one available item from the workroom'

    actual=$("$root/stockroom" 'no-matching-equipment-in-this-fixture')
    [[ -z $actual ]] || fail 'A query with no match should return an empty list'
  done
}

test_case 'fleet entrypoint: the helper passes while the nested launcher selects shared stock' \
  test_fleet_entrypoint_reproduces_nested_launcher_bug
test_case 'fleet entrypoint: populated workroom launches and searches exercise actual results' \
  test_fleet_entrypoint_has_working_launch_and_search_controls
