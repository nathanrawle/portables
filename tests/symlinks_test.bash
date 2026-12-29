#!/usr/bin/env bash

make_symlinks_fixture() {
  local fixture_root="$1"
  local repo="$fixture_root/repo"

  mkdir -p \
    "$repo/home/.config/git" \
    "$repo/home/.config/nvim" \
    "$repo/home/.codex" \
    "$repo/home/.claude" \
    "$repo/home/.local/share/zsh/functions" \
    "$repo/home/Library/Application Support/example"

  repo="$(cd "$repo" && pwd -P)" || return 1

  cp "$REPO_ROOT/symlinks" "$REPO_ROOT/log" "$REPO_ROOT/.gitignore" "$repo/"
  cp -R "$REPO_ROOT/lib" "$repo/lib"
  git -C "$repo" init -q
  printf '.DS_Store\n' >"$repo/.global-gitignore"
  git -C "$repo" config core.excludesfile "$repo/.global-gitignore"

  printf 'repo zshrc\n' >"$repo/home/.zshrc"
  printf 'repo bashrc\n' >"$repo/home/.bashrc"
  printf 'repo ds store\n' >"$repo/home/.DS_Store"
  cat >"$repo/home/.config/git/config" <<'EOF'
[core]
  editor = vi
EOF
  printf 'repo git ignore\n' >"$repo/home/.config/git/ignore"
  printf 'repo nvim init\n' >"$repo/home/.config/nvim/init.lua"
  printf 'repo codex ds store\n' >"$repo/home/.codex/.DS_Store"
  printf 'repo function\n' >"$repo/home/.local/share/zsh/functions/plain-func"
  printf 'repo ignored zcp\n' >"$repo/home/.local/share/zsh/functions/zcp"
  printf 'repo ignored zln\n' >"$repo/home/.local/share/zsh/functions/zln"
  printf 'repo library\n' >"$repo/home/Library/Application Support/example/config"

  ln -s plain-func "$repo/home/.local/share/zsh/functions/symlink-func"
  ln -s nvim "$repo/home/.config/editor"
  cp "$REPO_ROOT/home/.codex/AGENTS.md" "$repo/home/.codex/"
  cp "$REPO_ROOT/home/.claude/CLAUDE.md" "$repo/home/.claude/"

  printf '%s\n' "$repo"
}

run_symlinks() {
  local repo="$1"
  local home="$2"
  local os="${OS:-Darwin}"
  shift 2

  HOME="$home" OS="$os" LOG_THRESHOLD=4 bash "$repo/symlinks" "$@"
}

test_default_links_tree_and_replaces_conflicts() {
  local repo home
  unset LINK_CONFLICT_MODE

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home/.config/git" "$home/.bashrc"
  printf 'local zshrc\n' >"$home/.zshrc"
  printf 'local nested\n' >"$home/.bashrc/nested"
  printf 'local only\n' >"$home/.config/git/local-only"

  run_symlinks "$repo" "$home"

  assert_symlink_to "$home/.zshrc" "$repo/home/.zshrc"
  assert_symlink_to "$home/.bashrc" "$repo/home/.bashrc"
  assert_symlink_to "$home/.config/git/config" "$repo/home/.config/git/config"
  assert_symlink_to "$home/.config/nvim/init.lua" "$repo/home/.config/nvim/init.lua"
  assert_symlink_to "$home/.local/share/zsh/functions/plain-func" "$repo/home/.local/share/zsh/functions/plain-func"
  assert_symlink_to "$home/.local/share/zsh/functions/symlink-func" "$repo/home/.local/share/zsh/functions/symlink-func"
  assert_symlink_to "$home/.codex/AGENTS.md" "$repo/home/.codex/AGENTS.md"
  assert_symlink_to "$home/.claude/CLAUDE.md" "$repo/home/.claude/CLAUDE.md"
  assert_not_exists "$home/.DS_Store"
  assert_not_exists "$home/.codex/.DS_Store"
  assert_not_exists "$home/.local/share/zsh/functions/zcp"
  assert_not_exists "$home/.local/share/zsh/functions/zln"
  assert_file_contents "$home/.config/git/local-only" "local only"
}

test_skip_conflict_mode_preserves_existing_path() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home"
  printf 'local zshrc\n' >"$home/.zshrc"

  LINK_CONFLICT_MODE=skip run_symlinks "$repo" "$home" .zshrc
  assert_file_contents "$home/.zshrc" "local zshrc"

  LINK_CONFLICT_MODE=force run_symlinks "$repo" "$home" --no-clobber .zshrc
  assert_file_contents "$home/.zshrc" "local zshrc"
}

test_help_lists_only_supported_conflict_flag() {
  local repo home output rc=0

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home"

  output="$(run_symlinks "$repo" "$home" --help)"
  [[ "$output" == *--no-clobber* ]] || fail "help omits --no-clobber: $output"
  [[ "$output" != *--force* ]] || fail "help advertises --force: $output"

  run_symlinks "$repo" "$home" --force .zshrc 2>/dev/null || rc=$?
  assert_eq 2 "$rc"
  assert_not_exists "$home/.zshrc"
}

test_explicit_file_links_only_that_file() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"

  run_symlinks "$repo" "$home" .zshrc

  assert_symlink_to "$home/.zshrc" "$repo/home/.zshrc"
  assert_not_exists "$home/.bashrc"
  assert_not_exists "$home/.config/git/config"
}

test_explicit_directory_links_that_subtree() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"

  run_symlinks "$repo" "$home" .config/git

  assert_symlink_to "$home/.config/git/config" "$repo/home/.config/git/config"
  assert_symlink_to "$home/.config/git/ignore" "$repo/home/.config/git/ignore"
  assert_not_exists "$home/.zshrc"
  assert_not_exists "$home/.config/nvim/init.lua"
}

test_explicit_dot_links_root_with_clean_targets() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"

  run_symlinks "$repo" "$home" .

  assert_symlink_to "$home/.zshrc" "$repo/home/.zshrc"
  assert_symlink_to "$home/.config/git/config" "$repo/home/.config/git/config"
}

test_backup_conflict_mode_preserves_conflict_as_backup() {
  local repo home
  local -a backups

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home"
  printf 'local zshrc\n' >"$home/.zshrc"

  LINK_CONFLICT_MODE=backup run_symlinks "$repo" "$home" .zshrc

  assert_symlink_to "$home/.zshrc" "$repo/home/.zshrc"
  shopt -s nullglob
  backups=( "$home"/.zshrc.bak.* )
  shopt -u nullglob
  [[ ${#backups[@]} -eq 1 ]] || fail "expected exactly one backup for .zshrc"
  assert_file_contents "${backups[0]}" "local zshrc"
}

test_force_conflict_mode_replaces_existing_path() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home"
  printf 'local zshrc\n' >"$home/.zshrc"

  LINK_CONFLICT_MODE=force run_symlinks "$repo" "$home" .zshrc

  assert_symlink_to "$home/.zshrc" "$repo/home/.zshrc"
}

test_non_darwin_default_prunes_library_payload() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"

  OS=Linux run_symlinks "$repo" "$home"

  assert_symlink_to "$home/.config/git/config" "$repo/home/.config/git/config"
  assert_not_exists "$home/Library"
}

test_darwin_default_links_library_payload() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"

  OS=Darwin run_symlinks "$repo" "$home"

  assert_symlink_to \
    "$home/Library/Application Support/example/config" \
    "$repo/home/Library/Application Support/example/config"
}

test_symlinked_directory_tree_links_into_existing_destination() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home/.config/editor"
  printf 'keep\n' >"$home/.config/editor/local"

  run_symlinks "$repo" "$home" .config/editor

  assert_file_contents "$home/.config/editor/local" "keep"
  assert_symlink_to "$home/.config/editor/init.lua" "$repo/home/.config/editor/init.lua"
  [[ ! -L "$home/.config/editor" ]] || fail "expected editor directory to remain real"
}

test_no_ignore_overrides_default_ignore_behavior() {
  local repo home

  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"

  run_symlinks "$repo" "$home" --no-ignore .

  assert_symlink_to "$home/.DS_Store" "$repo/home/.DS_Store"
  assert_symlink_to "$home/.codex/.DS_Store" "$repo/home/.codex/.DS_Store"
  assert_symlink_to "$home/.local/share/zsh/functions/zcp" "$repo/home/.local/share/zsh/functions/zcp"
  assert_symlink_to "$home/.local/share/zsh/functions/zln" "$repo/home/.local/share/zsh/functions/zln"
}

test_case "symlinks: default run links tree and replaces conflicts" \
  test_default_links_tree_and_replaces_conflicts
test_case "symlinks: skip mode and --no-clobber preserve existing path" \
  test_skip_conflict_mode_preserves_existing_path
test_case "symlinks: help lists only the supported conflict flag" \
  test_help_lists_only_supported_conflict_flag
test_case "symlinks: explicit file links only that file" \
  test_explicit_file_links_only_that_file
test_case "symlinks: explicit directory links that subtree" \
  test_explicit_directory_links_that_subtree
test_case "symlinks: explicit dot links root with clean targets" \
  test_explicit_dot_links_root_with_clean_targets
test_case "symlinks: backup conflict mode preserves conflict as backup" \
  test_backup_conflict_mode_preserves_conflict_as_backup
test_case "symlinks: force conflict mode replaces existing path" \
  test_force_conflict_mode_replaces_existing_path
test_case "symlinks: non-Darwin default prunes Library payload" \
  test_non_darwin_default_prunes_library_payload
test_case "symlinks: Darwin default links Library payload" \
  test_darwin_default_links_library_payload
test_case "symlinks: symlinked directory trees merge into existing destinations" \
  test_symlinked_directory_tree_links_into_existing_destination
test_case "symlinks: --no-ignore links ignored paths" \
  test_no_ignore_overrides_default_ignore_behavior

test_alias_cannot_damage_source() {
  local repo home mode
  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home/.config"
  ln -s "$repo/home/.config/nvim" "$home/.config/nvim"
  for mode in force backup; do
    LINK_CONFLICT_MODE="$mode" run_symlinks "$repo" "$home" .config/nvim
    assert_file_contents "$repo/home/.config/nvim/init.lua" 'repo nvim init'
    [[ ! -L "$repo/home/.config/nvim/init.lua" ]] || fail 'source replaced with link'
  done
}

test_alias_cannot_overwrite_other_repository_files() {
  local repo home mode
  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home/.config" "$repo/other"
  ln -s "$repo/other" "$home/.config/nvim"
  printf 'keep me\n' >"$repo/other/init.lua"
  for mode in force backup; do
    if LINK_CONFLICT_MODE="$mode" run_symlinks "$repo" "$home" .config/nvim; then
      fail "accepted a destination inside the repository in $mode mode"
    fi
    [[ -f "$repo/other/init.lua" && ! -L "$repo/other/init.lua" ]] || fail 'repository file replaced'
    printf 'keep me\n' | cmp - "$repo/other/init.lua"
  done
}

test_git_negations_and_builtin_ignores() {
  local repo home
  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  git -C "$repo" config core.excludesfile /dev/null
  printf 'home/*.txt\n!home/keep.txt\n' >>"$repo/.gitignore"
  printf keep >"$repo/home/keep.txt"
  printf ignore >"$repo/home/ignore.txt"
  run_symlinks "$repo" "$home"
  assert_symlink_to "$home/keep.txt" "$repo/home/keep.txt"
  assert_not_exists "$home/ignore.txt"
  assert_not_exists "$home/.DS_Store"
}

test_link_failure_continues_independent_paths() {
  local repo home
  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home"
  printf blocker >"$home/.config"
  if run_symlinks "$repo" "$home" .config/nvim .bashrc; then fail 'failure hidden'; fi
  assert_symlink_to "$home/.bashrc" "$repo/home/.bashrc"
  assert_file_contents "$home/.config" blocker
}

test_backup_does_not_overwrite_previous_backup() {
  local repo home
  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  mkdir -p "$home" "$TEST_TMPDIR/bin"
  printf '#!/bin/sh\nprintf "fixed\\n"\n' >"$TEST_TMPDIR/bin/date"
  chmod +x "$TEST_TMPDIR/bin/date"
  printf previous >"$home/.zshrc.bak.fixed"
  printf current >"$home/.zshrc"
  PATH="$TEST_TMPDIR/bin:$PATH" LINK_CONFLICT_MODE=backup run_symlinks "$repo" "$home" .zshrc
  assert_file_contents "$home/.zshrc.bak.fixed" previous
  assert_file_contents "$home/.zshrc.bak.fixed.1" current
}

test_unusual_filenames_and_alias_ignores() {
  local repo home name
  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  name=$'a # [file]\twith\nnewlines'
  printf unusual >"$repo/home/$name"
  printf 'home/.config/nvim/ignored\n' >>"$repo/.gitignore"
  printf hidden >"$repo/home/.config/nvim/ignored"
  run_symlinks "$repo" "$home"
  assert_symlink_to "$home/$name" "$repo/home/$name"
  assert_not_exists "$home/.config/editor/ignored"
}

test_loop_reports_failure_without_hiding_other_links() {
  local repo home
  repo="$(make_symlinks_fixture "$TEST_TMPDIR")"
  home="$TEST_TMPDIR/home"
  ln -s . "$repo/home/loop"
  if run_symlinks "$repo" "$home"; then fail 'loop not reported'; fi
  assert_symlink_to "$home/.bashrc" "$repo/home/.bashrc"
}

test_case 'symlinks: directory aliases cannot damage sources in force or backup mode' test_alias_cannot_damage_source
test_case 'symlinks: directory aliases cannot overwrite other repository files' test_alias_cannot_overwrite_other_repository_files
test_case 'symlinks: negation and built-in ignore rules work independently' test_git_negations_and_builtin_ignores
test_case 'symlinks: errors preserve independent links and return failure' test_link_failure_continues_independent_paths
test_case 'symlinks: backup collisions preserve both versions' test_backup_does_not_overwrite_previous_backup
test_case 'symlinks: NUL records preserve unusual names and directory alias ignore rules' test_unusual_filenames_and_alias_ignores
test_case 'symlinks: loops fail while other links continue' test_loop_reports_failure_without_hiding_other_links
