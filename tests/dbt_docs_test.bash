test_dbt_docs_launch() {
  local shell output log result
  cd "$TEST_TMPDIR" || return 1
  sed 's|/tmp/dbt-docs-serve-|./dbt-docs-serve-|g' "$REPO_ROOT/home/.aliases.sh" > aliases.sh
  cat > dbt <<'SCRIPT'
#!/bin/sh
echo "dbt $* failed" >&2
exit 23
SCRIPT
  chmod +x dbt

  for shell in bash zsh; do
    log="./dbt-docs-serve-$shell"
    result=0
    output=$(HOME="$PWD" PATH="$PWD:$PATH" "$shell" -fc '
      if [ -n "${BASH_VERSION:-}" ]; then shopt -s expand_aliases; else unsetopt bgnice; fi
      tag=$0
      date() { echo "$tag"; }
      . ./aliases.sh
      eval serve-dbtdocs || exit 1
      wait "$!"
    ' "$shell" 2>&1) || result=$?
    assert_eq 23 "$result" "$shell should leave the failing job in the background" || return 1
    assert_eq "Launching dbt docs in the background. Check $log for errors." "$output" || return 1
    assert_eq "dbt docs serve failed" "$(cat "$log")" "$shell should log stderr" || return 1
  done
}

test_case "dbt docs: Bash and Zsh report the log for a failed background launch" test_dbt_docs_launch
