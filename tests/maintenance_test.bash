#!/usr/bin/env bash

maintenance_fixture() {
  export FIXTURE="$TEST_TMPDIR/repo with spaces"
  export HOME="$TEST_TMPDIR/home with spaces"
  export TRACE="$TEST_TMPDIR/trace"
  export PACKAGE_STATE="$TEST_TMPDIR/package-state"
  export OS=Darwin ID= VERSION_ID= HOST=maintenance-test
  export PATH="$TEST_TMPDIR/bin:$PATH"
  mkdir -p "$FIXTURE/home" "$FIXTURE/machine-tools" "$HOME" "$TEST_TMPDIR/bin"
  FIXTURE="$(cd "$FIXTURE" && pwd -P)"
  HOME="$(cd "$HOME" && pwd -P)"
  export XDG_CONFIG_HOME="$HOME/.config" GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_NOSYSTEM=1
  unset BASH_ENV ENV GIT_CONFIG_SYSTEM GIT_CONFIG_COUNT
  cp "$REPO_ROOT/instantiate" "$REPO_ROOT/configure" "$REPO_ROOT/symlinks" "$REPO_ROOT/log" "$FIXTURE/"
  cp -R "$REPO_ROOT/lib" "$FIXTURE/lib"
  : >"$PACKAGE_STATE"
  printf 'shell\n' >"$FIXTURE/home/.zshrc"
cat >"$TEST_TMPDIR/bin/brew" <<'EOF'
#!/usr/bin/env bash
printf 'brew %s\n' "$*" >>"$TRACE"
case "$1" in
  list)
    kind=${2#--}
    grep -qx "$kind:$3" "$PACKAGE_STATE"
    ;;
  install)
    shift
    kind=${1#--}
    shift
    rc=0
    for package in "$@"; do
      if [[ "$package" = broken ]]; then
        rc=1
      else
        grep -qx "$kind:$package" "$PACKAGE_STATE" || printf '%s:%s\n' "$kind" "$package" >>"$PACKAGE_STATE"
      fi
    done
    exit "$rc"
    ;;
esac
EOF
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/xcode-select"
  chmod +x "$TEST_TMPDIR/bin/"*
}

test_maintenance_configure_context_and_continuation() {
  maintenance_fixture
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
printf '%s|%s|%s\n' "$PORTABLES" "$OS" "$1" >>"$TRACE"
exit 7
EOF
  printf 'echo second >>"$TRACE"\n' >"$FIXTURE/machine-tools/b.sh"
  if PORTABLES=/wrong bash "$FIXTURE/configure" a b; then fail 'failure hidden'; fi
  assert_file_contents "$TRACE" "$FIXTURE|Darwin|config
second"
}

test_maintenance_validation_precedes_work() {
  maintenance_fixture
  printf 'echo touched >>"$TRACE"\n' >"$FIXTURE/machine-tools/a.sh"
  local rc=0
  bash "$FIXTURE/configure" a ../a || rc=$?
  assert_eq 2 "$rc"
  assert_not_exists "$TRACE"
  rc=0
  bash "$FIXTURE/symlinks" .zshrc ../outside || rc=$?
  assert_eq 2 "$rc"
  assert_not_exists "$HOME/.zshrc"
}

test_maintenance_bootstrap_configures_once_after_install() {
  maintenance_fixture
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in
  install) printf 'syspkgmgr:one\nsyspkgmgr:two\n' ;;
  config) echo configured-a >>"$TRACE" ;;
esac
EOF
  cat >"$FIXTURE/machine-tools/b.sh" <<'EOF'
case "$1" in config) echo configured-existing >>"$TRACE" ;; esac
EOF
  bash "$FIXTURE/instantiate"
  assert_symlink_to "$HOME/.maintenance-test.env" "$FIXTURE/home/.maintenance-test.env"
  assert_eq "$FIXTURE" "$(env -u PORTABLES bash -c '. "$1"; printf "%s" "$PORTABLES"' _ "$HOME/.maintenance-test.env")"
  assert_eq 1 "$(grep -c '^configured-a$' "$TRACE")"
  assert_eq 1 "$(grep -c '^configured-existing$' "$TRACE")"
  [[ "$(tail -2 "$TRACE")" = $'configured-a\nconfigured-existing' ]] || fail 'configuration before installation finished'
}

test_maintenance_install_failure_blocks_only_owner() {
  maintenance_fixture
  local output="$TEST_TMPDIR/output"
  cat >"$FIXTURE/machine-tools/00-self.sh" <<'EOF'
case "$1" in
  install) echo self-install ;;
  self-install) echo installed-self >>"$TRACE" ;;
esac
EOF
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in
  install) echo syspkgmgr:broken ;;
  config) echo BAD >>"$TRACE" ;;
esac
EOF
  cat >"$FIXTURE/machine-tools/b.sh" <<'EOF'
case "$1" in
  install) echo syspkgmgr:good ;;
  config) echo independent >>"$TRACE" ;;
esac
EOF
  if bash "$FIXTURE/instantiate" >"$output" 2>&1; then fail 'installation failure hidden'; fi
  assert_eq 1 "$(grep -c '^installed-self$' "$TRACE")"
  assert_eq 1 "$(grep -c 'ensuring syspkgmgr:good ' "$output")"
  assert_eq 1 "$(sed -n '/failed or blocked step(s):/,$p' "$output" | grep -Fc 'syspkgmgr:broken for a.sh')"
  grep -q '^independent$' "$TRACE" || fail 'independent config skipped'
  if grep -q BAD "$TRACE"; then fail 'failed owner configured'; fi
}

test_maintenance_requirement_hook_failure_blocks_only_owner() {
  maintenance_fixture
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in
  install) exit 7 ;;
  config) echo BAD >>"$TRACE" ;;
esac
EOF
  cat >"$FIXTURE/machine-tools/b.sh" <<'EOF'
case "$1" in
  install) echo syspkgmgr:good ;;
  config) echo independent >>"$TRACE" ;;
esac
EOF
  if bash "$FIXTURE/instantiate"; then fail 'requirement-hook failure hidden'; fi
  grep -q '^brew install --formula good$' "$TRACE" || fail 'independent install skipped'
  grep -q '^independent$' "$TRACE" || fail 'independent config skipped'
  if grep -q BAD "$TRACE"; then fail 'failed inventory owner configured'; fi
}

test_maintenance_unknown_requirement_blocks_installation() {
  maintenance_fixture
  printf '[[ "$1" != install ]] || echo magic:package\n' >"$FIXTURE/machine-tools/a.sh"
  if bash "$FIXTURE/instantiate"; then fail 'unknown token accepted'; fi
  if grep -q 'brew install' "$TRACE"; then fail 'installed after invalid inventory'; fi
}

test_maintenance_cask_dispatch() {
  maintenance_fixture
  printf '[[ "$1" != install ]] || echo syspkgmgr:cask:example\n' >"$FIXTURE/machine-tools/a.sh"
  bash "$FIXTURE/instantiate"
  grep -q '^brew install --cask example$' "$TRACE" || fail 'incorrect cask dispatch'
  if grep -q 'brew tap' "$TRACE"; then fail 'cask dispatched as tap'; fi
}

test_maintenance_batches_system_packages() {
  maintenance_fixture
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
[[ "$1" != install ]] || printf '%s\n' syspkgmgr:one syspkgmgr:two syspkgmgr:cask:first
EOF
  cat >"$FIXTURE/machine-tools/b.sh" <<'EOF'
[[ "$1" != install ]] || printf '%s\n' syspkgmgr:two syspkgmgr:three syspkgmgr:cask:second
EOF
  bash "$FIXTURE/instantiate"
  assert_eq 1 "$(grep -c '^brew install --formula ' "$TRACE")"
  assert_eq 1 "$(grep -c '^brew install --cask ' "$TRACE")"
  grep -q '^brew install --formula one two three$' "$TRACE" || fail 'formula batch missing or reordered'
  grep -q '^brew install --cask first second$' "$TRACE" || fail 'cask batch missing or reordered'
}

test_maintenance_failed_batch_retries_missing_packages() {
  maintenance_fixture
  export OS=Linux ID=ubuntu
  cat >"$TEST_TMPDIR/bin/sudo" <<'EOF'
#!/bin/sh
exec "$@"
EOF
  cat >"$TEST_TMPDIR/bin/apt-get" <<'EOF'
#!/usr/bin/env bash
printf 'apt-get %s\n' "$*" >>"$TRACE"
[[ "$1" = install ]] || exit 0
shift
packages=()
for package in "$@"; do [[ "$package" = -* ]] || packages+=( "$package" ); done
if [[ ${#packages[@]} -gt 1 ]]; then exit 100; fi
[[ "${packages[0]}" != broken ]] || exit 100
printf 'apt:%s\n' "${packages[0]}" >>"$PACKAGE_STATE"
EOF
  cat >"$TEST_TMPDIR/bin/dpkg-query" <<'EOF'
#!/usr/bin/env bash
grep -qx "apt:${!#}" "$PACKAGE_STATE" && printf 'install ok installed'
EOF
  chmod +x "$TEST_TMPDIR/bin/sudo" "$TEST_TMPDIR/bin/apt-get" "$TEST_TMPDIR/bin/dpkg-query"
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in install) echo syspkgmgr:broken ;; config) echo BAD >>"$TRACE" ;; esac
EOF
  cat >"$FIXTURE/machine-tools/b.sh" <<'EOF'
case "$1" in install) echo syspkgmgr:good ;; config) echo independent >>"$TRACE" ;; esac
EOF
  if bash "$FIXTURE/instantiate"; then fail 'unavailable package accepted'; fi
  grep -q '^apt-get install -y broken good$' "$TRACE" || fail 'initial package batch missing'
  grep -q '^apt-get install -y broken$' "$TRACE" || fail 'missing package was not retried'
  grep -q '^apt-get install -y good$' "$TRACE" || fail 'valid package was not recovered'
  grep -q '^independent$' "$TRACE" || fail 'recovered package owner remained blocked'
  if grep -q BAD "$TRACE"; then fail 'unavailable package owner configured'; fi
}

test_maintenance_batches_bootstrap_packages() {
  maintenance_fixture
  local original_path="$PATH" command_path command
  for command in bash dirname readlink tr hostname mktemp cp awk mv rm ln chmod mkdir; do
    command_path="$(PATH="$original_path" command -v "$command")"
    ln -sf "$command_path" "$TEST_TMPDIR/bin/$command"
  done
  cat >"$TEST_TMPDIR/bin/sudo" <<'EOF'
#!/bin/sh
exec "$@"
EOF
  cat >"$TEST_TMPDIR/bin/apt-get" <<'EOF'
#!/usr/bin/env bash
printf 'apt-get %s\n' "$*" >>"$TRACE"
case "$1" in
  install)
    shift
    for package in "$@"; do
      [[ "$package" = -* ]] && continue
      printf '#!/bin/sh\nexit 0\n' >"$BOOTSTRAP_BIN/$package"
      chmod +x "$BOOTSTRAP_BIN/$package"
    done
    ;;
esac
EOF
  chmod +x "$TEST_TMPDIR/bin/sudo" "$TEST_TMPDIR/bin/apt-get"
  export BOOTSTRAP_BIN="$TEST_TMPDIR/bin"
  OS=Linux ID=ubuntu PATH="$TEST_TMPDIR/bin" bash "$FIXTURE/instantiate"
  grep -q '^apt-get install -y curl git$' "$TRACE" ||
    fail "bootstrap package batch missing from: $(tr '\n' ';' <"$TRACE")"
}

test_maintenance_git_writes_owned_defaults() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  ln -sf "$(command -v git)" "$TEST_TMPDIR/bin/git"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/git-credential-manager"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/git-credential-oauth"
  chmod +x "$TEST_TMPDIR/bin/git-credential-manager" "$TEST_TMPDIR/bin/git-credential-oauth"
  export PATH="$TEST_TMPDIR/bin:/usr/bin:/bin"
  export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
  bash "$FIXTURE/configure" gcm
  assert_eq $'\nmanager\nosxkeychain' \
    "$(git config --global --includes --get-all credential.helper)"
  OS=Linux ID=ubuntu bash "$FIXTURE/configure" gcm
  assert_eq $'\ncache --timeout 21600\noauth' \
    "$(git config --global --includes --get-all credential.helper)"
  OS=Linux ID=ubuntu bash "$FIXTURE/configure" gcm
  assert_eq 1 "$(git config --file "$HOME/.gitconfig" --get-all include.path | wc -l | tr -d ' ')"
}

test_maintenance_terraform_shares_plugin_cache() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/terraform.sh" "$FIXTURE/machine-tools/"
  cp "$REPO_ROOT/home/.terraformrc" "$FIXTURE/home/"
  bash "$FIXTURE/symlinks" .terraformrc
  OS=Linux ID=ubuntu bash "$FIXTURE/configure" terraform
  [[ -d "$HOME/.terraform.d/plugin-cache" ]] || fail 'plugin cache directory missing'
  [[ "$(readlink "$HOME/.terraformrc")" = "$FIXTURE/home/.terraformrc" ]] || fail '.terraformrc not linked'
  grep -qx 'plugin_cache_dir = "$HOME/.terraform.d/plugin-cache"' "$HOME/.terraformrc" ||
    fail 'plugin_cache_dir setting missing'
}

test_maintenance_git_requires_supported_version() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/git.sh" "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  cat >"$TEST_TMPDIR/bin/git" <<'EOF'
#!/bin/sh
if [ "$1" = version ]; then
  printf 'git version 2.29.9\n'
  exit 0
fi
exit 99
EOF
  chmod +x "$TEST_TMPDIR/bin/git"
  local hook script action output rc
  for hook in "$FIXTURE/machine-tools/git.sh install" \
    "$FIXTURE/machine-tools/git.sh config" "$FIXTURE/machine-tools/gcm.sh config"; do
    script=${hook% *}
    action=${hook##* }
    rc=0
    output="$(bash "$script" "$action" 2>&1)" || rc=$?
    assert_eq 1 "$rc"
    [[ "$output" = *'Git 2.30 or newer required (found 2.29.9)'* ]] ||
      fail "unsupported Git failure was unclear: $output"
  done
  assert_not_exists "$HOME/.config/git/portables-credentials.conf"
}

test_maintenance_gh_declares_system_package() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gh.sh" "$FIXTURE/machine-tools/"
  assert_eq syspkgmgr:gh \
    "$(OS=Linux ID=ubuntu PATH=/usr/bin:/bin bash "$FIXTURE/machine-tools/gh.sh" install)"
  assert_eq syspkgmgr:github-cli \
    "$(OS=Linux ID=arch PATH=/usr/bin:/bin bash "$FIXTURE/machine-tools/gh.sh" install)"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/gh"
  chmod +x "$TEST_TMPDIR/bin/gh"
  assert_eq '' \
    "$(OS=Linux ID=ubuntu PATH="$TEST_TMPDIR/bin:/usr/bin:/bin" bash "$FIXTURE/machine-tools/gh.sh" install)"
}

test_maintenance_git_uses_xdg_fragments() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/git.sh" "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  ln -sf "$(command -v git)" "$TEST_TMPDIR/bin/git"
  mkdir -p "$FIXTURE/home/.config/git"
  cp "$REPO_ROOT/home/.config/git/config" "$FIXTURE/home/.config/git/config"
  git config --file "$FIXTURE/home/.config/git/config" --unset-all user.name
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/git-credential-manager"
  chmod +x "$TEST_TMPDIR/bin/git-credential-manager"
  export PATH="$TEST_TMPDIR/bin:/usr/bin:/bin"
  bash "$FIXTURE/symlinks" .config/git/config
  unset GIT_CONFIG_GLOBAL
  GIT_NAME='Portable User' GIT_EMAIL=portable@example.com bash "$FIXTURE/configure" git gcm
  assert_eq 'Portable User' "$(git config --file "$HOME/.gitconfig" --get user.name)"
  assert_eq portable@example.com "$(git config --file "$HOME/.gitconfig" --get user.email)"
  assert_eq $'\nmanager\nosxkeychain' \
    "$(git config --file "$HOME/.config/git/portables-credentials.conf" --get-all credential.helper)"
  assert_eq $'gitbutler_config\nlocal.conf\nportables-credentials.conf' \
    "$(git config --file "$HOME/.config/git/config" --get-all include.path)"
  assert_eq true \
    "$(git config --file "$HOME/.config/git/config" --get credential.https://dev.azure.com.useHttpPath)"
  printf 'ignored-by-xdg\n' >"$HOME/.config/git/ignore"
  mkdir "$TEST_TMPDIR/git-repo"
  git -C "$TEST_TMPDIR/git-repo" init -q
  printf 'ignored\n' >"$TEST_TMPDIR/git-repo/ignored-by-xdg"
  git -C "$TEST_TMPDIR/git-repo" check-ignore -q ignored-by-xdg || fail 'standard XDG ignore file not used'
}

maintenance_gcm_fixture() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  ln -sf "$(command -v git)" "$TEST_TMPDIR/bin/git"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/git-credential-manager"
  chmod +x "$TEST_TMPDIR/bin/git-credential-manager"
  export PATH="$TEST_TMPDIR/bin:/usr/bin:/bin"
}

test_maintenance_git_requires_default_managed_include() {
  maintenance_gcm_fixture
  unset GIT_CONFIG_GLOBAL
  local output rc=0 managed="$HOME/.config/git/portables-credentials.conf"
  output="$(bash "$FIXTURE/configure" gcm 2>&1)" || rc=$?
  assert_eq 1 "$rc"
  [[ "$output" = *'tracked Git config does not include'* ]] ||
    fail "missing tracked include failure was unclear: $output"
  assert_not_exists "$managed"
}

test_maintenance_git_preserves_machine_overlay() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/git.sh" "$FIXTURE/machine-tools/"
  unset GIT_CONFIG_GLOBAL
  printf '[user]\n  name = Work User\n  email = work@example.com\n  signingKey = key-id\n' >"$HOME/.gitconfig"
  bash "$FIXTURE/configure" git
  assert_file_contents "$HOME/.gitconfig" \
    $'[user]\n  name = Work User\n  email = work@example.com\n  signingKey = key-id'
}

test_maintenance_git_rejects_pre_managed_helpers() {
  maintenance_gcm_fixture
  local config="$HOME/explicit.gitconfig" key managed original output rc
  managed="$HOME/.config/git/portables-credentials.conf"
  GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
  original="$(cat "$managed")"
  for key in credential.helper credential.https://example.com.helper \
    credential.https://github.com/org.helper; do
    : >"$config"
    git config --file "$config" "$key" custom
    git config --file "$config" --add include.path "$managed"
    rc=0
    output="$(GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm 2>&1)" || rc=$?
    assert_eq 1 "$rc"
    [[ "$output" = *"credential helper before managed credentials: $key"* ]] ||
      fail "unsupported helper failure was unclear: $output"
    assert_file_contents "$managed" "$original"
  done
}

test_maintenance_git_checks_relative_explicit_config() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  ln -sf "$(command -v git)" "$TEST_TMPDIR/bin/git"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/git-credential-manager"
  chmod +x "$TEST_TMPDIR/bin/git-credential-manager"
  export PATH="$TEST_TMPDIR/bin:/usr/bin:/bin"
  local config='overlay dir/rel.gitconfig' managed original original_managed output rc=0
  managed="$HOME/.config/git/portables-credentials.conf"
  cd "$HOME" || return 1

  GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
  assert_eq "$managed" "$(git config --file "$config" --get-all include.path)"
  git config --file "$config" --add credential.helper after-include
  original="$(cat "$config")"
  GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
  assert_file_contents "$config" "$original"
  assert_eq $'\nmanager\nosxkeychain\nafter-include' \
    "$(git config --file "$config" --includes --get-all credential.helper)"

  printf '[credential]\n  helper = custom\n' >"$config"
  original="$(cat "$config")"
  original_managed="$(cat "$managed")"
  output="$(GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm 2>&1)" || rc=$?
  assert_eq 1 "$rc"
  [[ "$output" = *'credential helper before managed credentials: credential.helper'* ]] ||
    fail "unsupported helper failure was unclear: $output"
  assert_file_contents "$config" "$original"
  assert_file_contents "$managed" "$original_managed"
}

test_maintenance_git_rejects_pre_managed_conditionals() {
  maintenance_gcm_fixture
  local config="$HOME/explicit.gitconfig" managed original output rc=0
  managed="$HOME/.config/git/portables-credentials.conf"
  GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
  original="$(cat "$managed")"
  : >"$config"
  git config --file "$config" "includeIf.gitdir:$HOME/work/**.path" "$HOME/work.gitconfig"
  git config --file "$config" --add include.path "$managed"
  output="$(GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm 2>&1)" || rc=$?
  assert_eq 1 "$rc"
  [[ "$output" = *'conditional include before managed credentials'* ]] ||
    fail "unsupported conditional failure was unclear: $output"
  assert_file_contents "$managed" "$original"
}

test_maintenance_git_preserves_machine_credential_overrides() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  ln -sf "$(command -v git)" "$TEST_TMPDIR/bin/git"
  mkdir -p "$FIXTURE/home/.config/git" "$HOME/.config/git"
  cp "$REPO_ROOT/home/.config/git/config" "$FIXTURE/home/.config/git/config"
  ln -s "$FIXTURE/home/.config/git/config" "$HOME/.config/git/config"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/git-credential-manager"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/gh"
  chmod +x "$TEST_TMPDIR/bin/git-credential-manager" "$TEST_TMPDIR/bin/gh"
  export PATH="$TEST_TMPDIR/bin:/usr/bin:/bin"
  unset GIT_CONFIG_GLOBAL
  git config --file "$HOME/.gitconfig" --add credential.helper manager
  git config --file "$HOME/.gitconfig" --add credential.helper oauth
  for host in github.com gist.github.com; do
    git config --file "$HOME/.gitconfig" --add "credential.https://$host.helper" ''
    git config --file "$HOME/.gitconfig" --add "credential.https://$host.helper" \
      "!$TEST_TMPDIR/bin/gh auth git-credential"
  done
  git config --file "$HOME/.gitconfig" --add core.excludesFile "$HOME/.gitignore"
  git config --file "$HOME/.gitconfig" --add core.excludesFile "$HOME/.config/git/ignore"
  git config --file "$HOME/.gitconfig" \
    "includeIf.gitdir:$HOME/work/**.path" "$HOME/work.gitconfig"
  bash "$FIXTURE/configure" gcm
  local managed="$HOME/.config/git/portables-credentials.conf"
  assert_eq $'\nmanager\nosxkeychain' \
    "$(git config --file "$managed" --get-all credential.helper)"
  assert_eq $'\n'"!'$TEST_TMPDIR/bin/gh' auth git-credential"$'\nmanager\nosxkeychain' \
    "$(git config --file "$managed" --get-all credential.https://github.com.helper)"
  assert_eq $'manager\noauth' \
    "$(git config --file "$HOME/.gitconfig" --get-all credential.helper)"
  for host in github.com gist.github.com; do
    assert_eq $'\n'"!$TEST_TMPDIR/bin/gh auth git-credential" \
      "$(git config --file "$HOME/.gitconfig" --get-all "credential.https://$host.helper")"
  done
  assert_eq "$HOME/.gitignore"$'\n'"$HOME/.config/git/ignore" \
    "$(git config --file "$HOME/.gitconfig" --get-all core.excludesFile)"
  assert_eq "$HOME/work.gitconfig" \
    "$(git config --file "$HOME/.gitconfig" \
      --get "includeIf.gitdir:$HOME/work/**.path")"
}

test_maintenance_git_recognizes_equivalent_managed_includes() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  ln -sf "$(command -v git)" "$TEST_TMPDIR/bin/git"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/git-credential-manager"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_TMPDIR/bin/gh"
  chmod +x "$TEST_TMPDIR/bin/git-credential-manager" "$TEST_TMPDIR/bin/gh"
  export PATH="$TEST_TMPDIR/bin:/usr/bin:/bin"
  mkdir -p "$HOME/.config/git"
  local config included managed
  managed="$HOME/.config/git/portables-credentials.conf"
  for included in '~/.config/git/portables-credentials.conf' \
    '.config/git/portables-credentials.conf'; do
    config="$HOME/${included%%/*}.gitconfig"
    printf '[include]\n  path = %s\n[credential]\n  helper = after-include\n' "$included" >"$config"
    GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
    assert_eq 1 "$(git config --file "$config" --get-all include.path | wc -l | tr -d ' ')"
    assert_eq "$included" "$(git config --file "$config" --get include.path)"
    assert_eq $'\n'"!'$TEST_TMPDIR/bin/gh' auth git-credential"$'\nmanager\nosxkeychain' \
      "$(git config --file "$managed" --get-all credential.https://github.com.helper)"
  done
  local nested="$HOME/nested.gitconfig" unrelated="$HOME/unrelated.gitconfig"
  printf '[include]\n  path = %s\n' "$managed" >"$nested"
  : >"$unrelated"
  config="$HOME/transitive.gitconfig"
  printf '[include]\n  path = %s\n[credential]\n  helper = after-include\n[include]\n  path = %s\n' \
    "$nested" "$unrelated" >"$config"
  GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
  assert_eq "$nested"$'\n'"$unrelated" \
    "$(git config --file "$config" --get-all include.path)"
  assert_eq $'\nmanager\nosxkeychain\nafter-include' \
    "$(git config --file "$config" --includes --get-all credential.helper)"
}

test_maintenance_git_rejects_duplicate_managed_includes() {
  maintenance_gcm_fixture
  mkdir -p "$HOME/.config/git"
  local config="$HOME/explicit.gitconfig" managed="$HOME/.config/git/portables-credentials.conf" \
    original original_managed output rc=0
  GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
  original_managed="$(cat "$managed")"
  printf '[include]\n  path = ~/.config/git/portables-credentials.conf\n[include]\n  path = %s\n' \
    "$managed" >"$config"
  original="$(cat "$config")"
  output="$(GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm 2>&1)" || rc=$?
  assert_eq 1 "$rc"
  [[ "$output" = *'managed credentials included 2 times'* ]] ||
    fail "duplicate include failure was unclear: $output"
  assert_file_contents "$config" "$original"
  assert_file_contents "$managed" "$original_managed"
}

test_maintenance_git_resets_system_helpers_and_prefers_gh() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  ln -sf "$(command -v git)" "$TEST_TMPDIR/bin/git"
  local gh_dir="$HOME/gh dir 'quoted"
  mkdir -p "$gh_dir"
  cat >"$gh_dir/gh" <<'EOF'
#!/bin/sh
cat >/dev/null
if [ "$1 $2 $3" = 'auth git-credential get' ]; then
  printf 'username=gh-user\npassword=gh-password\n'
fi
EOF
  cat >"$TEST_TMPDIR/bin/git-credential-manager" <<'EOF'
#!/bin/sh
cat >/dev/null
if [ "$1" = get ]; then
  printf 'username=manager-user\npassword=manager-password\n'
fi
EOF
  cat >"$TEST_TMPDIR/bin/git-credential-system" <<'EOF'
#!/bin/sh
cat >/dev/null
if [ "$1" = get ]; then
  printf 'username=system-user\npassword=system-password\n'
fi
EOF
  chmod +x "$gh_dir/gh" "$TEST_TMPDIR/bin/git-credential-manager" \
    "$TEST_TMPDIR/bin/git-credential-system"
  export PATH="$gh_dir:$TEST_TMPDIR/bin:/usr/bin:/bin"
  mkdir -p "$HOME/.config/git"
  local config="$HOME/explicit.gitconfig" system="$HOME/system.gitconfig" credential
  git config --file "$system" credential.helper system
  unset GIT_CONFIG_NOSYSTEM
  export GIT_CONFIG_SYSTEM="$system"
  GIT_CONFIG_GLOBAL="$config" bash "$FIXTURE/configure" gcm
  credential="$(printf 'protocol=https\nhost=example.com\n\n' | \
    GIT_CONFIG_GLOBAL="$config" git credential fill)"
  [[ "$credential" = *$'username=manager-user\npassword=manager-password'* ]] ||
    fail 'managed reset did not replace the system helper'
  credential="$(printf 'protocol=https\nhost=github.com\n\n' | \
    GIT_CONFIG_GLOBAL="$config" git credential fill)"
  [[ "$credential" = *$'username=gh-user\npassword=gh-password'* ]] ||
    fail 'managed defaults took precedence over the GitHub CLI helper'
}

test_maintenance_wrappers_preserve_failure_and_scope() {
  maintenance_fixture
  cat >"$TEST_TMPDIR/bin/bash" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TRACE"
exit 7
EOF
  chmod +x "$TEST_TMPDIR/bin/bash"
  PORTABLES="$FIXTURE" zsh -fc '
    fpath=( "$1/home/.local/share/zsh/functions" $fpath )
    autoload -Uz relink retune reinstantiate
    LOG_NAME=original
    for wrapper in relink retune reinstantiate; do
      rc=0
      "$wrapper" || rc=$?
      [[ $rc != 0 && $LOG_NAME = original ]] || exit 1
    done
  ' _ "$REPO_ROOT"
  assert_eq 4 "$(wc -l <"$TRACE" | tr -d ' ')"
}

test_maintenance_wrappers_help_has_no_followup() {
  maintenance_fixture
  PORTABLES="$FIXTURE" zsh -fc '
    fpath=( "$1/home/.local/share/zsh/functions" $fpath )
    autoload -Uz retune
    retune --help
  ' _ "$REPO_ROOT"
  assert_not_exists "$HOME/.zshrc"
}

test_case 'maintenance: configuration initializes context and continues independently' test_maintenance_configure_context_and_continuation
test_case 'maintenance: validates complete invocation before work' test_maintenance_validation_precedes_work
test_case 'maintenance: bootstrap configures existing tools once after installation' test_maintenance_bootstrap_configures_once_after_install
test_case 'maintenance: failed installations block only their owner' test_maintenance_install_failure_blocks_only_owner
test_case 'maintenance: failed requirement hooks block only their owner' test_maintenance_requirement_hook_failure_blocks_only_owner
test_case 'maintenance: unknown requirements block installation' test_maintenance_unknown_requirement_blocks_installation
test_case 'maintenance: casks use brew install' test_maintenance_cask_dispatch
test_case 'maintenance: system packages use deduplicated batches' test_maintenance_batches_system_packages
test_case 'maintenance: failed package batches retry only missing packages' test_maintenance_failed_batch_retries_missing_packages
test_case 'maintenance: bootstrap packages share one transaction' test_maintenance_batches_bootstrap_packages
test_case 'maintenance: gh declares its system package when missing' test_maintenance_gh_declares_system_package
test_case 'maintenance: Git writes owned OS defaults' test_maintenance_git_writes_owned_defaults
test_case 'maintenance: Terraform shares one provider plugin cache' test_maintenance_terraform_shares_plugin_cache
test_case 'maintenance: Git requires version 2.30 or newer' test_maintenance_git_requires_supported_version
test_case 'maintenance: Git writes generated settings through XDG fragments' test_maintenance_git_uses_xdg_fragments
test_case 'maintenance: Git requires the default managed include' test_maintenance_git_requires_default_managed_include
test_case 'maintenance: Git preserves the machine-specific overlay' test_maintenance_git_preserves_machine_overlay
test_case 'maintenance: Git rejects helpers before the managed include' test_maintenance_git_rejects_pre_managed_helpers
test_case 'maintenance: Git checks relative explicit config' test_maintenance_git_checks_relative_explicit_config
test_case 'maintenance: Git rejects conditionals before the managed include' test_maintenance_git_rejects_pre_managed_conditionals
test_case 'maintenance: Git preserves machine credential overrides' test_maintenance_git_preserves_machine_credential_overrides
test_case 'maintenance: Git recognizes equivalent managed includes' test_maintenance_git_recognizes_equivalent_managed_includes
test_case 'maintenance: Git rejects duplicate managed includes' test_maintenance_git_rejects_duplicate_managed_includes
test_case 'maintenance: Git resets system helpers and prefers gh' test_maintenance_git_resets_system_helpers_and_prefers_gh
test_case 'maintenance: Zsh wrappers preserve failures and caller state' test_maintenance_wrappers_preserve_failure_and_scope
test_case 'maintenance: wrapper help does not relink or prompt' test_maintenance_wrappers_help_has_no_followup

test_maintenance_linux_package_backends() {
  maintenance_fixture
  cat >"$TEST_TMPDIR/bin/sudo" <<'EOF'
#!/bin/sh
exec "$@"
EOF
  cat >"$TEST_TMPDIR/bin/package-stub" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >>"$TRACE"
backend=${0##*/}
case "$backend:$1" in
  dnf:check-update) exit 100 ;;
  dpkg-query:*) grep -qx "apt:${!#}" "$PACKAGE_STATE" && printf 'install ok installed';;
  rpm:*) grep -qx "dnf:${!#}" "$PACKAGE_STATE" ;;
  pacman:-Q) grep -qx "pacman:$2" "$PACKAGE_STATE" ;;
  apt-get:install|dnf:install|pacman:-S)
    case "$backend" in apt-get) kind=apt ;; *) kind=$backend ;; esac
    for package in "$@"; do
      [[ "$package" = -* || "$package" = install ]] && continue
      grep -qx "$kind:$package" "$PACKAGE_STATE" || printf '%s:%s\n' "$kind" "$package" >>"$PACKAGE_STATE"
    done
    ;;
esac
EOF
  chmod +x "$TEST_TMPDIR/bin/"*
  local cmd distro
  for cmd in apt-get dpkg-query rpm dnf pacman; do
    ln -s package-stub "$TEST_TMPDIR/bin/$cmd"
  done
  printf '[[ "$1" != install ]] || echo syspkgmgr:example\n' >"$FIXTURE/machine-tools/a.sh"
  for distro in ubuntu debian pop arch fedora; do
    : >"$PACKAGE_STATE"
    OS=Linux ID="$distro" bash "$FIXTURE/instantiate"
  done
  grep -q '^apt-get install -y example$' "$TRACE" || fail 'apt dispatch missing'
  grep -q '^pacman -S --needed --noconfirm example$' "$TRACE" || fail 'pacman dispatch missing'
  grep -q '^dnf install -y example$' "$TRACE" || fail 'dnf status 100 rejected'
  if grep -qE 'upgrade|-Syu|-Sy ' "$TRACE"; then fail 'unexpected blanket upgrade or partial refresh'; fi
}

test_maintenance_language_backends_and_ordering() {
  maintenance_fixture
  mkdir -p "$HOME/.nvm"
  cat >"$HOME/.nvm/nvm.sh" <<'EOF'
nvm() {
  printf 'nvm %s\n' "$*" >>"$TRACE"
  if [[ "$1" = version ]]; then printf 'N/A\n'; return 3; fi
}
EOF
  cat >"$TEST_TMPDIR/bin/language-stub" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >>"$TRACE"
case "${0##*/}:$1:$2" in
  uv:python:find|npm:list:*) exit 1 ;;
esac
EOF
  chmod +x "$TEST_TMPDIR/bin/language-stub"
  local cmd
  for cmd in uv python3 pipx npm; do ln -s language-stub "$TEST_TMPDIR/bin/$cmd"; done
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in
  install)
    printf '%s\n' uv:ruff uv:python:3.12 uv:python:3.13 nvm:20 nvm:22 pip:example pipx:one pipx:two npm:example
    ;;
  config) echo configured >>"$TRACE" ;;
esac
EOF
  bash "$FIXTURE/instantiate"
  grep -q '^uv python install 3.12$' "$TRACE" || fail 'Python request lost'
  grep -q '^uv python install 3.13$' "$TRACE" || fail 'second Python request lost'
  grep -q '^nvm install 20$' "$TRACE" || fail 'Node request lost'
  grep -q '^nvm install 22$' "$TRACE" || fail 'second Node request lost'
  grep -q '^python3 -m pip install --user example$' "$TRACE" || fail 'pip dispatch missing'
  grep -q '^pipx install one$' "$TRACE" || fail 'pipx request lost'
  grep -q '^pipx install two$' "$TRACE" || fail 'second pipx request lost'
  assert_eq configured "$(tail -1 "$TRACE")"
  if grep -qE 'self update|install -U|pipx install one two' "$TRACE"; then fail 'unexpected upgrade or batching'; fi
}

test_maintenance_nvm_activates_node_for_npm() {
  maintenance_fixture
  mkdir -p "$HOME/.nvm"
  cat >"$HOME/.nvm/nvm.sh" <<'EOF'
nvm() {
  printf 'nvm %s\n' "$*" >>"$TRACE"
  case "$1" in
    version) printf 'v24.0.0\n' ;;
    use) export NODE_ACTIVE=1 ;;
  esac
}
EOF
  cat >"$TEST_TMPDIR/bin/npm" <<'EOF'
#!/usr/bin/env bash
[[ "${NODE_ACTIVE:-}" = 1 ]] || exit 7
printf 'npm %s\n' "$*" >>"$TRACE"
[[ "$1" != list ]]
EOF
  chmod +x "$TEST_TMPDIR/bin/npm"
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in
  install) printf '%s\n' nvm:--lts npm:example ;;
  config) echo configured >>"$TRACE" ;;
esac
EOF
  bash "$FIXTURE/instantiate"
  grep -q '^nvm use --lts$' "$TRACE" || fail 'installed Node version was not activated'
  grep -q '^npm install -g example$' "$TRACE" || fail 'npm did not inherit the active Node environment'
  assert_eq configured "$(tail -1 "$TRACE")"
}

test_maintenance_bash32_bootstrap() {
  maintenance_fixture
  ln -s /bin/bash "$TEST_TMPDIR/bin/bash"
  printf '[[ "$1" != install ]] || echo syspkgmgr:example\n' >"$FIXTURE/machine-tools/a.sh"
  /bin/bash "$FIXTURE/instantiate"
  assert_exists "$HOME/.maintenance-test.env"
}

test_maintenance_hook_protocol() {
  local script rc
  for script in "$REPO_ROOT"/machine-tools/*.sh; do
    rc=0
    bash "$script" unknown >/dev/null 2>&1 || rc=$?
    assert_eq 2 "$rc" "invalid action accepted by $script"
    bash "$script" --help >/dev/null
  done
}

test_maintenance_bash_requires_framework_file() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/bash.sh" "$FIXTURE/machine-tools/"
  local framework="$HOME/.oh-my-bash/oh-my-bash.sh"
  mkdir -p "$framework"
  if bash "$FIXTURE/configure" bash; then fail 'accepted a directory as the Bash framework'; fi

  rmdir "$framework"
  printf '# framework\n' >"$HOME/framework.sh"
  ln -s "$HOME/framework.sh" "$framework"
  bash "$FIXTURE/configure" bash
}

test_maintenance_configs_do_not_upgrade_or_rewrite_payload() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/python.sh" "$REPO_ROOT/machine-tools/bash.sh" "$FIXTURE/machine-tools/"
  mkdir -p "$HOME/.local/share/venvs/monty/.venv/bin" "$HOME/.config/python" "$HOME/.oh-my-bash"
  printf '#!/bin/sh\nexit 0\n' >"$HOME/.local/share/venvs/monty/.venv/bin/python"
  chmod +x "$HOME/.local/share/venvs/monty/.venv/bin/python"
  printf '# framework\n' >"$HOME/.oh-my-bash/oh-my-bash.sh"
  printf example >"$HOME/.config/python/monty"
  cat >"$TEST_TMPDIR/bin/uv" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TRACE"
EOF
  chmod +x "$TEST_TMPDIR/bin/uv"
  bash "$FIXTURE/configure" python bash
  if grep -q -- '-U\|upgrade\|venv --' "$TRACE"; then fail 'existing environment changed unnecessarily'; fi
  grep -q '^pip install --python ' "$TRACE" || fail 'missing requirements not ensured'
  assert_not_exists "$FIXTURE/home/.bashrc"
}

test_maintenance_go_removes_partial_tree_before_restore() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/go.sh" "$FIXTURE/machine-tools/"
  export GO_BACKUP="$TEST_TMPDIR/go-backup"
  export GO_INSTALL_ROOT="$TEST_TMPDIR/usr-local-go"
  mkdir -p "$GO_INSTALL_ROOT/bin"
  printf original >"$GO_INSTALL_ROOT/bin/go"
  cat >"$TEST_TMPDIR/bin/curl" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  if [[ "$1" = -o ]]; then : >"$2"; exit 0; fi
  shift
done
exit 2
EOF
  cat >"$TEST_TMPDIR/bin/tar" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  if [[ "$1" = -C ]]; then directory=$2; break; fi
  shift
done
mkdir -p "$directory/go/bin"
printf '#!/bin/sh\nexit 0\n' >"$directory/go/bin/go"
chmod +x "$directory/go/bin/go"
EOF
  cat >"$TEST_TMPDIR/bin/sudo" <<'EOF'
#!/usr/bin/env bash
set -eu
case "$*" in
  "mktemp -d $GO_INSTALL_ROOT.backup.XXXXXX") mkdir "$GO_BACKUP"; echo "$GO_BACKUP" ;;
  "mv $GO_INSTALL_ROOT $GO_BACKUP/go") mv "$GO_INSTALL_ROOT" "$GO_BACKUP/go" ;;
  "mv $GO_BACKUP/go $GO_INSTALL_ROOT") mv "$GO_BACKUP/go" "$GO_INSTALL_ROOT" ;;
  "rm -rf -- $GO_INSTALL_ROOT") rm -rf -- "$GO_INSTALL_ROOT" ;;
  "mv "*"/go $GO_INSTALL_ROOT")
    mkdir -p "$GO_INSTALL_ROOT/bin"
    printf partial >"$GO_INSTALL_ROOT/bin/go"
    printf failed >"$TRACE"
    exit 1 ;;
  *) exit 2 ;;
esac
EOF
  chmod +x "$TEST_TMPDIR/bin/curl" "$TEST_TMPDIR/bin/tar" "$TEST_TMPDIR/bin/sudo"
  if bash "$FIXTURE/machine-tools/go.sh" self-install; then fail 'failed Go install returned success'; fi
  assert_file_contents "$TRACE" failed
  assert_file_contents "$GO_INSTALL_ROOT/bin/go" original
}

test_case 'maintenance: existing Linux package managers dispatch without blanket upgrades' test_maintenance_linux_package_backends
test_case 'maintenance: language backends preserve requests and configure last' test_maintenance_language_backends_and_ordering
test_case 'maintenance: NVM activates Node for the npm phase' test_maintenance_nvm_activates_node_for_npm
test_case 'maintenance: bootstrap runs with system Bash' test_maintenance_bash32_bootstrap
test_case 'maintenance: every hook validates actions and supports help' test_maintenance_hook_protocol
test_case 'maintenance: Bash requires a framework file and accepts a symlink' test_maintenance_bash_requires_framework_file
test_case 'maintenance: configuration completes missing setup without upgrades' test_maintenance_configs_do_not_upgrade_or_rewrite_payload
test_case 'maintenance: failed Go install removes partial tree before restore' test_maintenance_go_removes_partial_tree_before_restore

test_maintenance_skipped_requirement_does_not_block_independent_owner() {
  maintenance_fixture
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in install) printf 'syspkgmgr:broken\nsyspkgmgr:shared\n' ;; esac
EOF
  cat >"$FIXTURE/machine-tools/b.sh" <<'EOF'
case "$1" in install) echo syspkgmgr:shared ;; config) echo independent >>"$TRACE" ;; esac
EOF
  if bash "$FIXTURE/instantiate"; then fail 'failure hidden'; fi
  grep -q '^brew install --formula broken shared$' "$TRACE" || fail 'system requirements were not batched'
  grep -q '^independent$' "$TRACE" || fail 'independent owner incorrectly blocked'
}

test_maintenance_machine_env_preserves_settings_and_mode() {
  maintenance_fixture
  printf 'export EXTRA=preserved\nexport PORTABLES=/old\n' >"$FIXTURE/home/.maintenance-test.env"
  chmod 640 "$FIXTURE/home/.maintenance-test.env"
  printf '[[ "$1" != config ]] || printf "%%s" "$EXTRA" >>"$TRACE"\n' >"$FIXTURE/machine-tools/a.sh"
  bash "$FIXTURE/instantiate"
  assert_symlink_to "$HOME/.maintenance-test.env" "$FIXTURE/home/.maintenance-test.env"
  grep -q '^export EXTRA=preserved$' "$FIXTURE/home/.maintenance-test.env" || fail 'setting removed'
  assert_eq 1 "$(grep -c '^export PORTABLES=' "$FIXTURE/home/.maintenance-test.env")"
  assert_eq preserved "$(tail -1 "$TRACE")"
  local mode
  mode="$(stat -c '%a' "$FIXTURE/home/.maintenance-test.env" 2>/dev/null || stat -f '%Lp' "$FIXTURE/home/.maintenance-test.env")"
  assert_eq 640 "$mode"
  printf 'export WRITTEN_THROUGH_HOME=1\n' >>"$HOME/.maintenance-test.env"
  grep -q '^export WRITTEN_THROUGH_HOME=1$' "$FIXTURE/home/.maintenance-test.env" ||
    fail 'home machine environment does not write through to repository source'
}

test_maintenance_machine_env_replaces_home_conflict_by_default() {
  maintenance_fixture
  unset LINK_CONFLICT_MODE
  printf 'local machine settings\n' >"$HOME/.maintenance-test.env"
  bash "$FIXTURE/instantiate"
  assert_symlink_to "$HOME/.maintenance-test.env" "$FIXTURE/home/.maintenance-test.env"
}

test_maintenance_machine_env_skip_mode_preserves_home_conflict() {
  maintenance_fixture
  printf 'local machine settings\n' >"$HOME/.maintenance-test.env"
  printf '[[ "$1" != config ]] || echo configured >>"$TRACE"\n' >"$FIXTURE/machine-tools/a.sh"
  if LINK_CONFLICT_MODE=skip bash "$FIXTURE/instantiate"; then
    fail 'conflicting home machine environment accepted'
  fi
  assert_file_contents "$HOME/.maintenance-test.env" 'local machine settings'
  assert_eq configured "$(tail -1 "$TRACE")"
}

test_maintenance_machine_env_rejects_repository_symlink() {
  maintenance_fixture
  printf 'external settings\n' >"$TEST_TMPDIR/external.env"
  ln -s "$TEST_TMPDIR/external.env" "$FIXTURE/home/.maintenance-test.env"
  local output rc=0
  output="$(bash "$FIXTURE/instantiate" 2>&1)" || rc=$?
  assert_eq 1 "$rc"
  [[ "$output" = *'repository machine env must not be a symlink:'* ]] ||
    fail 'repository source rejection was unclear'
  assert_file_contents "$TEST_TMPDIR/external.env" 'external settings'
}

test_maintenance_symlinked_entrypoints() {
  maintenance_fixture
  ln -s "$FIXTURE/configure" "$TEST_TMPDIR/configure-link"
  printf 'printf "%%s" "$PORTABLES" >"$TRACE"\n' >"$FIXTURE/machine-tools/a.sh"
  bash "$TEST_TMPDIR/configure-link" a
  assert_file_contents "$TRACE" "$FIXTURE"
}

test_maintenance_git_refuses_source_writes() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/gcm.sh" "$FIXTURE/machine-tools/"
  export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$FIXTURE/home/tracked-gitconfig"
  printf '[user]\n  name = preserved\n' >"$GIT_CONFIG_GLOBAL"
  if bash "$FIXTURE/configure" gcm; then fail 'repository config accepted as runtime destination'; fi
  assert_file_contents "$GIT_CONFIG_GLOBAL" $'[user]\n  name = preserved'
}

test_maintenance_restart_responses() {
  maintenance_fixture
  export WRAPPER_DIR="$REPO_ROOT/home/.local/share/zsh/functions" PORTABLES="$FIXTURE" SHELL="$TEST_TMPDIR/fake-shell"
  printf '#!/bin/sh\nprintf "RESULT:replaced:end\\n"\n' >"$SHELL"
  printf '#!/bin/sh\n: >"%s/fallback-used"\n' "$TEST_TMPDIR" >"$TEST_TMPDIR/fallback-shell"
  chmod +x "$SHELL"
  chmod +x "$TEST_TMPDIR/fallback-shell"
  cat >"$TEST_TMPDIR/wrapper.zsh" <<'EOF'
fpath=( "$WRAPPER_DIR" $fpath )
autoload -Uz relink
[[ -z "${FALLBACK_SHELL:-}" ]] || commands[zsh]="$FALLBACK_SHELL"
original_fpath=$FPATH
reply=original shell=original
relink "$@"
rc=$?
[[ $FPATH = "$original_fpath" && $reply = original && $shell = original ]] || exit 1
print "RESULT:return:${rc}:end"
EOF
  zsh -fc '
    zmodload zsh/zpty || exit 1
    for answer in n N "" y Y; do
      zpty -b worker zsh -fi "$1/wrapper.zsh"
      output= ready=0 chunk=
      for ((attempt = 0; attempt < 200; attempt++)); do
        chunk=
        zpty -r worker chunk
        output+=$chunk
        if [[ "$output" = *"replace the shell now?"* ]]; then ready=1; break; fi
        sleep 0.05
      done
      (( ready )) || { zpty -d worker; print -u2 "prompt missing: $output"; exit 1; }
      printf -v input "%s\n" "$answer"
      zpty -w -n worker "$input"
      output= ready=0 chunk=
      for ((attempt = 0; attempt < 200; attempt++)); do
        chunk=
        zpty -r worker chunk
        output+=$chunk
        if [[ "$output" = *RESULT:*:end* ]]; then ready=1; break; fi
        sleep 0.05
      done
      zpty -d worker
      (( ready )) || { print -u2 "result missing for answer [$answer]: $output"; exit 1; }
      case "$answer" in
        y|Y) [[ "$output" = *RESULT:replaced:end* ]] || exit 1 ;;
        *) [[ "$output" = *RESULT:return:0:end* ]] || exit 1 ;;
      esac
    done
    # Only relink is installed. The restart helper must load from the checkout.
    functions_dir=.local/share/zsh/functions
    mkdir -p "$HOME/$functions_dir" "$PORTABLES/home/$functions_dir"
    cp "$WRAPPER_DIR/portables-restart-shell" "$PORTABLES/home/$functions_dir/"
    cp "$WRAPPER_DIR/relink" "$HOME/$functions_dir/"
    export WRAPPER_DIR="$HOME/$functions_dir" SHELL=-zsh FALLBACK_SHELL="$1/fallback-shell"
    zpty -b worker zsh -fi "$1/wrapper.zsh" .zshrc
    output= ready=0 chunk=
    for ((attempt = 0; attempt < 200; attempt++)); do
      chunk=
      zpty -r worker chunk
      output+=$chunk
      if [[ "$output" = *"replace the shell now?"* ]]; then ready=1; break; fi
      sleep 0.05
    done
    (( ready )) || { zpty -d worker; print -u2 "fallback prompt missing: $output"; exit 1; }
    printf -v input "%s\n" y
    zpty -w -n worker "$input"
    output= ready=0 chunk=
    for ((attempt = 0; attempt < 200; attempt++)); do
      if [[ -e "$1/fallback-used" ]]; then ready=1; break; fi
      chunk=
      zpty -r worker chunk 2>/dev/null || true
      output+=$chunk
      sleep 0.05
    done
    zpty -d worker
    (( ready )) || {
      print -u2 "fallback shell not used: $output"
      exit 1
    }
  ' _ "$TEST_TMPDIR"
}

test_maintenance_relink_help_skips_restart() {
  maintenance_fixture
  export WRAPPER_REPO="$REPO_ROOT" PORTABLES="$FIXTURE"
  cat >"$TEST_TMPDIR/wrapper-help.zsh" <<'EOF'
fpath=( "$WRAPPER_REPO/home/.local/share/zsh/functions" $fpath )
autoload -Uz relink
relink --no-clobber --help
print "RESULT:return:${?}:end"
EOF
  zsh -fc '
    zmodload zsh/zpty || exit 1
    zpty -b worker zsh -fi "$1/wrapper-help.zsh"
    output= ready=0 chunk=
    for ((attempt = 0; attempt < 200; attempt++)); do
      chunk=
      zpty -r worker chunk
      output+=$chunk
      [[ "$output" != *"replace the shell now?"* ]] || {
        zpty -d worker
        print -u2 "help prompted for shell replacement: $output"
        exit 1
      }
      if [[ "$output" = *RESULT:return:0:end* ]]; then ready=1; break; fi
      sleep 0.05
    done
    zpty -d worker
    (( ready )) || { print -u2 "help invocation did not return: $output"; exit 1; }
  ' _ "$TEST_TMPDIR"
}

zsh_config_fixture() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/zsh.sh" "$FIXTURE/machine-tools/"
  export ZMV_TARGET="$TEST_TMPDIR/current/share/zsh/5.10/functions/zmv"
  mkdir -p "$(dirname "$ZMV_TARGET")" "$HOME/.local/share/zsh/functions" "$FIXTURE/home/.local/share/zsh/functions"
  printf '# zmv\n' >"$ZMV_TARGET"
  cat >"$TEST_TMPDIR/bin/zsh" <<'EOF'
#!/bin/sh
printf '%s\n' "$ZMV_TARGET"
EOF
  chmod +x "$TEST_TMPDIR/bin/zsh"
  mkdir -p "$HOME/.oh-my-zsh"
  printf '# framework\n' >"$HOME/.oh-my-zsh/oh-my-zsh.sh"
}

test_maintenance_zsh_migrates_managed_function_links() {
  zsh_config_fixture
  ln -s "$FIXTURE/home/.local/share/zsh/functions/zcp" "$HOME/.local/share/zsh/functions/zcp"
  ln -s "$ZMV_TARGET" "$FIXTURE/home/.local/share/zsh/functions/zln"
  ln -s "$FIXTURE/home/.local/share/zsh/functions/zln" "$HOME/.local/share/zsh/functions/zln"
  bash "$FIXTURE/configure" zsh
  assert_symlink_to "$HOME/.local/share/zsh/functions/zcp" "$ZMV_TARGET"
  assert_symlink_to "$HOME/.local/share/zsh/functions/zln" "$ZMV_TARGET"

  ln -sfn "$TEST_TMPDIR/old/share/zsh/5.9/functions/zmv" "$HOME/.local/share/zsh/functions/zcp"
  bash "$FIXTURE/configure" zsh
  assert_symlink_to "$HOME/.local/share/zsh/functions/zcp" "$ZMV_TARGET"
  assert_symlink_to "$HOME/.local/share/zsh/functions/zln" "$ZMV_TARGET"
}

test_maintenance_zsh_preserves_unmanaged_function_links() {
  zsh_config_fixture
  printf '# custom\n' >"$TEST_TMPDIR/custom-zmv"
  ln -s "$TEST_TMPDIR/missing-custom" "$HOME/.local/share/zsh/functions/zcp"
  ln -s "$TEST_TMPDIR/custom-zmv" "$HOME/.local/share/zsh/functions/zln"
  if bash "$FIXTURE/configure" zsh; then fail 'unrelated broken function link accepted'; fi
  assert_symlink_to "$HOME/.local/share/zsh/functions/zcp" "$TEST_TMPDIR/missing-custom"
  assert_symlink_to "$HOME/.local/share/zsh/functions/zln" "$TEST_TMPDIR/custom-zmv"
}

test_maintenance_zsh_autocomplete_install_matrix() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/zsh-autocomplete.sh" "$FIXTURE/machine-tools/"
  local tool="$FIXTURE/machine-tools/zsh-autocomplete.sh" distro
  assert_eq syspkgmgr:zsh-autocomplete "$(OS=Darwin ID= bash "$tool" install)"
  assert_eq syspkgmgr:zsh-autocomplete "$(OS=Linux ID=arch bash "$tool" install)"
  for distro in ubuntu debian pop fedora; do
    assert_eq self-install "$(OS=Linux ID="$distro" bash "$tool" install)"
  done

  export XDG_DATA_HOME="$HOME/.local/share"
  mkdir -p "$XDG_DATA_HOME/zsh-autocomplete/z-async"
  printf '# plugin\n' >"$XDG_DATA_HOME/zsh-autocomplete/zsh-autocomplete.plugin.zsh"
  printf '# z-async\n' >"$XDG_DATA_HOME/zsh-autocomplete/z-async/z-async"
  assert_eq '' "$(OS=Linux ID=ubuntu bash "$tool" install)"
}

test_maintenance_zsh_autocomplete_pins_linux_clone() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/zsh-autocomplete.sh" "$FIXTURE/machine-tools/"
  export OS=Linux ID=ubuntu XDG_DATA_HOME="$HOME/.local/share"
  cat >"$TEST_TMPDIR/bin/git" <<'EOF'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >>"$TRACE"
destination=${!#}
mkdir -p "$destination/z-async"
printf '# plugin\n' >"$destination/zsh-autocomplete.plugin.zsh"
printf '# z-async\n' >"$destination/z-async/z-async"
EOF
  chmod +x "$TEST_TMPDIR/bin/git"
  bash "$FIXTURE/machine-tools/zsh-autocomplete.sh" self-install
  assert_exists "$XDG_DATA_HOME/zsh-autocomplete/zsh-autocomplete.plugin.zsh"
  assert_exists "$XDG_DATA_HOME/zsh-autocomplete/z-async/z-async"
  grep -Eq '^git clone --depth 1 --branch 26\.08\.04 -- https://github\.com/marlonrichert/zsh-autocomplete\.git .*/\.zsh-autocomplete\.[^/]+/source$' "$TRACE" ||
    fail 'zsh-autocomplete clone was not pinned to the stable release'
  bash "$FIXTURE/machine-tools/zsh-autocomplete.sh" self-install
  assert_eq 1 "$(grep -c '^git clone ' "$TRACE")"

  mv "$XDG_DATA_HOME/zsh-autocomplete" "$XDG_DATA_HOME/installed"
  mkdir -p "$XDG_DATA_HOME/zsh-autocomplete"
  printf 'preserve\n' >"$XDG_DATA_HOME/zsh-autocomplete/local-file"
  if bash "$FIXTURE/machine-tools/zsh-autocomplete.sh" self-install; then
    fail 'conflicting zsh-autocomplete path was replaced'
  fi
  assert_file_contents "$XDG_DATA_HOME/zsh-autocomplete/local-file" preserve
  assert_eq 1 "$(grep -c '^git clone ' "$TRACE")"
}

test_maintenance_opencode_completion() {
  maintenance_fixture
  local config="$HOME/.config/zsh" output
  mkdir -p "$config"
  local file
  for file in zstyles omz-config.zsh zsh-plugin-inits.zsh aliases.zsh keybinds.zsh \
              named-dirs.zsh fin.zsh zsh-syntax-highlighting.zsh; do
    : >"$config/$file"
  done
  # Keep system plugins and Homebrew out of the startup fixture.
  sed -e 's|/opt/homebrew|$HOME/absent|g' -e 's|/usr/local|$HOME/absent|g' \
      -e 's|/usr/share/zsh/plugins|$HOME/absent|g' \
      "$REPO_ROOT/home/.config/zsh/toolshinits.zsh" >"$config/toolshinits.zsh"
  cp "$REPO_ROOT/home/.config/zsh/opencode-completions.zsh" "$config/"
  printf 'autoload -Uz compinit && compinit -i -D\n' >"$config/oh-my-zsh.sh"
  printf '#!/bin/sh\necho unexpected invocation >&2\n' >"$TEST_TMPDIR/bin/opencode"
  chmod +x "$TEST_TMPDIR/bin/opencode"

  output="$(env -i HOME="$HOME" ZSH="$config" PATH="$TEST_TMPDIR/bin:/usr/bin:/bin" \
    "$(command -v zsh)" -dfc '
      HOST=maintenance-test
      : >"$HOME/.maintenance-test.env"
      source "$1"
      print -r -- "${_comps[opencode]}"
    ' _ "$REPO_ROOT/home/.zshrc" 2>&1)"
  assert_eq '_opencode' "$output"
}

test_maintenance_zsh_autocomplete_loads_xdg_source() {
  maintenance_fixture
  export XDG_DATA_HOME="$HOME/.local/share"
  printf '# local zshrc\n' >"$HOME/.zshrc"
  assert_eq unset "$(HOME="$HOME" zsh -dfc '
    source "$1"
    print -r -- "${skip_global_compinit:-unset}"
  ' _ "$REPO_ROOT/home/.zshenv")"
  rm "$HOME/.zshrc"
  ln -s "$REPO_ROOT/home/.zshrc" "$HOME/.zshrc"
  mkdir -p "$XDG_DATA_HOME/zsh-autocomplete"
  cat >"$XDG_DATA_HOME/zsh-autocomplete/zsh-autocomplete.plugin.zsh" <<'EOF'
typeset -gi PORTABLES_AUTOCOMPLETE_LOADS=$(( ${PORTABLES_AUTOCOMPLETE_LOADS:-0} + 1 ))
EOF
  mkdir -p "$HOME/.config/zsh"
  : >"$HOME/.config/zsh/opencode-completions.zsh"
  local init="$TEST_TMPDIR/toolshinits.zsh" output
  awk '!/^[[:space:]]+\/(opt\/homebrew|usr\/local|usr\/share\/zsh\/plugins)\/.*zsh-autocomplete/' \
    "$REPO_ROOT/home/.config/zsh/toolshinits.zsh" >"$init"
  output="$(HOME="$HOME" XDG_DATA_HOME="$XDG_DATA_HOME" PATH=/usr/bin:/bin zsh -dfc '
    source "$1"
    source "$2"
    for directory in $fpath; do
      [[ "$directory" = "$XDG_DATA_HOME/portables/zsh/zsh-completions/src" ]] && found=1
    done
    print -r -- "$PORTABLES_AUTOCOMPLETE_LOADS:$skip_global_compinit:${found:-0}"
  ' _ "$REPO_ROOT/home/.zshenv" "$init")"
  assert_eq '1:1:0' "$output"
}

test_maintenance_zsh_plugins_clean_failed_clones() {
  maintenance_fixture
  export OS=Linux ID=ubuntu XDG_DATA_HOME="$HOME/.local/share"
  local root="$XDG_DATA_HOME/portables/zsh" attempt rc
  cp "$REPO_ROOT/machine-tools/zsh-plugins.sh" "$FIXTURE/machine-tools/"
  mkdir -p "$root/.zsh-autosuggestions.abcdef"
  cat >"$TEST_TMPDIR/bin/git" <<'EOF'
#!/usr/bin/env bash
mkdir -p "${!#}"
exit 7
EOF
  chmod +x "$TEST_TMPDIR/bin/git"

  for attempt in 1 2; do
    rc=0
    bash "$FIXTURE/machine-tools/zsh-plugins.sh" self-install || rc=$?
    assert_eq 7 "$rc"
    assert_eq "$root/.zsh-autosuggestions.abcdef" "$(find "$root" -mindepth 1 -maxdepth 1)"
  done
}

test_maintenance_zsh_plugins_install_and_load_from_xdg() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/zsh-plugins.sh" "$FIXTURE/machine-tools/"
  local tool="$FIXTURE/machine-tools/zsh-plugins.sh"
  assert_eq $'syspkgmgr:zsh-autosuggestions\nsyspkgmgr:zsh-syntax-highlighting\nsyspkgmgr:zsh-completions\nsyspkgmgr:powerlevel10k' \
    "$(OS=Darwin ID= bash "$tool" install)"
  assert_eq self-install "$(OS=Linux ID=ubuntu bash "$tool" install)"

  export OS=Linux ID=ubuntu XDG_DATA_HOME="$HOME/.local/share"
  cat >"$TEST_TMPDIR/bin/git" <<'EOF'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >>"$TRACE"
destination=${!#}
mkdir -p "$destination"
case "$*" in
  *zsh-autosuggestions*) printf '# autosuggestions\n' >"$destination/zsh-autosuggestions.zsh" ;;
  *zsh-syntax-highlighting*) printf '# syntax highlighting\n' >"$destination/zsh-syntax-highlighting.zsh" ;;
  *zsh-completions*) mkdir -p "$destination/src"; printf '# completion\n' >"$destination/src/_git" ;;
  *powerlevel10k*) printf '# powerlevel10k\n' >"$destination/powerlevel10k.zsh-theme" ;;
esac
EOF
  chmod +x "$TEST_TMPDIR/bin/git"
  bash "$tool" self-install
  assert_eq '' "$(find "$XDG_DATA_HOME/portables/zsh" -maxdepth 1 -name '.*')"
  assert_exists "$XDG_DATA_HOME/portables/zsh/zsh-autosuggestions/zsh-autosuggestions.zsh"
  assert_exists "$XDG_DATA_HOME/portables/zsh/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
  assert_exists "$XDG_DATA_HOME/portables/zsh/zsh-completions/src/_git"
  assert_exists "$XDG_DATA_HOME/portables/zsh/powerlevel10k/powerlevel10k.zsh-theme"
  grep -Eq '^git clone --depth 1 --branch 0\.7\.1 -- https://github\.com/zsh-users/zsh-autosuggestions\.git ' "$TRACE" ||
    fail 'zsh-autosuggestions clone was not pinned'
  grep -Eq '^git clone --depth 1 --branch v1\.20\.0 -- https://github\.com/romkatv/powerlevel10k\.git ' "$TRACE" ||
    fail 'powerlevel10k clone was not pinned'

  mkdir -p "$XDG_DATA_HOME/portables/zsh/zsh-completions"
  printf 'preserve\n' >"$XDG_DATA_HOME/portables/zsh/zsh-completions/local-file"
  rm "$XDG_DATA_HOME/portables/zsh/zsh-completions/src/_git"
  if bash "$tool" self-install; then fail 'conflicting zsh plugin path was replaced'; fi
  assert_file_contents "$XDG_DATA_HOME/portables/zsh/zsh-completions/local-file" preserve

  cat >"$XDG_DATA_HOME/portables/zsh/zsh-autosuggestions/zsh-autosuggestions.zsh" <<'EOF'
typeset -gi PORTABLES_AUTOSUGGESTIONS_LOADS=$(( ${PORTABLES_AUTOSUGGESTIONS_LOADS:-0} + 1 ))
EOF
  cat >"$XDG_DATA_HOME/portables/zsh/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" <<'EOF'
typeset -gi PORTABLES_SYNTAX_HIGHLIGHTING_LOADS=$(( ${PORTABLES_SYNTAX_HIGHLIGHTING_LOADS:-0} + 1 ))
EOF
  local plugin_inits="$TEST_TMPDIR/zsh-plugin-inits.zsh"
  local syntax_highlighting="$TEST_TMPDIR/zsh-syntax-highlighting.zsh"
  awk '!/^[[:space:]]+\/(opt\/homebrew|usr\/local)\//' \
    "$REPO_ROOT/home/.config/zsh/zsh-plugin-inits.zsh" >"$plugin_inits"
  awk '!/^[[:space:]]+\/(opt\/homebrew|usr\/local)\//' \
    "$REPO_ROOT/home/.config/zsh/zsh-syntax-highlighting.zsh" >"$syntax_highlighting"
  assert_eq '1:1' "$(HOME="$HOME" XDG_DATA_HOME="$XDG_DATA_HOME" PROMPT_FW= zsh -dfc '
    source "$1"
    source "$2"
    print -r -- "$PORTABLES_AUTOSUGGESTIONS_LOADS:$PORTABLES_SYNTAX_HIGHLIGHTING_LOADS"
  ' _ "$plugin_inits" "$syntax_highlighting")"
}

test_maintenance_terraform_completion_registers_only_when_available() {
  maintenance_fixture
  cat >"$TEST_TMPDIR/bin/terraform" <<'EOF'
#!/bin/sh
printf 'plan\n'
EOF
  chmod +x "$TEST_TMPDIR/bin/terraform"
  local output
  output="$(PATH="$TEST_TMPDIR/bin:/usr/bin:/bin" zsh -dfc '
    autoload -Uz compinit
    compinit -D -i
    source "$1"
    # Stand in for ZLE while exercising the real Bash completion backend.
    compadd() { [[ $argv[-1] == plan ]] && print plan }
    compset() { print -r -- "$@" }
    _files() { print files }
    CURRENT=2
    for PREFIX in pl -var-file= -backend-config=; do
      words=(terraform "$PREFIX")
      "${_comps[terraform]}"
    done
  ' _ "$REPO_ROOT/home/.config/zsh/fin.zsh")"
  assert_eq $'plan\n-P *=\nfiles\n-P *=\nfiles' "$output"

  output="$(PATH=/usr/bin:/bin zsh -dfc '
    autoload -Uz compinit
    compinit -D -i
    source "$1"
    print -r -- "${_comps[terraform]:-unset}"
  ' _ "$REPO_ROOT/home/.config/zsh/fin.zsh")"
  assert_eq unset "$output"
}

test_case 'maintenance: unattempted requirements do not poison independent owners' test_maintenance_skipped_requirement_does_not_block_independent_owner
test_case 'maintenance: machine environment preserves settings and permissions' test_maintenance_machine_env_preserves_settings_and_mode
test_case 'maintenance: machine environment replaces conflicting home files by default' test_maintenance_machine_env_replaces_home_conflict_by_default
test_case 'maintenance: machine environment skip mode preserves conflicting home files' test_maintenance_machine_env_skip_mode_preserves_home_conflict
test_case 'maintenance: machine environment source must be a regular file' test_maintenance_machine_env_rejects_repository_symlink
test_case 'maintenance: symlinked entrypoints find their repository' test_maintenance_symlinked_entrypoints
test_case 'maintenance: Git never writes runtime settings into the repository' test_maintenance_git_refuses_source_writes
test_case 'maintenance: interactive restart accepts y/Y and declines Enter/n/N' test_maintenance_restart_responses
test_case 'maintenance: relink help after options skips restart' test_maintenance_relink_help_skips_restart
test_case 'maintenance: Zsh migrates only recognized function links' test_maintenance_zsh_migrates_managed_function_links
test_case 'maintenance: Zsh preserves unmanaged function links' test_maintenance_zsh_preserves_unmanaged_function_links
test_case 'maintenance: zsh-autocomplete selects supported installers' test_maintenance_zsh_autocomplete_install_matrix
test_case 'maintenance: zsh-autocomplete pins Linux self-install' test_maintenance_zsh_autocomplete_pins_linux_clone
test_case 'maintenance: OpenCode completion registers after compinit' test_maintenance_opencode_completion
test_case 'maintenance: zsh-autocomplete loads XDG source before compinit' test_maintenance_zsh_autocomplete_loads_xdg_source
test_case 'maintenance: managed Zsh plugins clean failed clones' test_maintenance_zsh_plugins_clean_failed_clones
test_case 'maintenance: managed Zsh plugins install and load from XDG' test_maintenance_zsh_plugins_install_and_load_from_xdg
test_case 'maintenance: Terraform completion registers only when available' test_maintenance_terraform_completion_registers_only_when_available

test_maintenance_default_python_reuses_installed_version() {
  maintenance_fixture
  cat >"$TEST_TMPDIR/bin/uv" <<'EOF'
#!/bin/sh
printf 'uv %s\n' "$*" >>"$TRACE"
if [ "$1 $2" = 'python find' ]; then command -v managed-python; fi
EOF
  printf '#!/bin/sh\nprintf "3.12.9\\n"\n' >"$TEST_TMPDIR/bin/managed-python"
  chmod +x "$TEST_TMPDIR/bin/uv" "$TEST_TMPDIR/bin/managed-python"
  printf '[[ "$1" != install ]] || echo uv:python:--default\n' >"$FIXTURE/machine-tools/a.sh"
  bash "$FIXTURE/instantiate"
  grep -q '^uv python install 3.12.9 --default$' "$TRACE" || fail 'default links would select a new Python version'
}

test_case 'maintenance: default Python setup retains the installed version' test_maintenance_default_python_reuses_installed_version

test_maintenance_python_creates_fresh_monty_directory() {
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/python.sh" "$FIXTURE/machine-tools/"
  mkdir -p "$HOME/.config/python"
  printf example >"$HOME/.config/python/monty"
  cat >"$TEST_TMPDIR/bin/uv" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" = venv ]]; then
  while [[ $# -gt 0 ]]; do
    if [[ "$1" = --directory ]]; then directory="$2"; break; fi
    shift
  done
  [[ -d "$directory" ]] || exit 2
  mkdir -p "$directory/.venv/bin"
  printf '#!/bin/sh\n' >"$directory/.venv/bin/python"
  chmod +x "$directory/.venv/bin/python"
fi
EOF
  chmod +x "$TEST_TMPDIR/bin/uv"
  bash "$FIXTURE/configure" python
  assert_exists "$HOME/.local/share/venvs/monty/.venv/bin/python"
}

test_maintenance_stale_metadata_allows_installed_requirements() {
  maintenance_fixture
  export OS=Linux ID=ubuntu
  cat >"$TEST_TMPDIR/bin/sudo" <<'EOF'
#!/bin/sh
exec "$@"
EOF
  cat >"$TEST_TMPDIR/bin/apt-get" <<'EOF'
#!/bin/sh
printf 'apt-get %s\n' "$*" >>"$TRACE"
[[ "$1" != update ]]
EOF
  cat >"$TEST_TMPDIR/bin/dpkg-query" <<'EOF'
#!/bin/sh
printf 'install ok installed'
EOF
  chmod +x "$TEST_TMPDIR/bin/sudo" "$TEST_TMPDIR/bin/apt-get" "$TEST_TMPDIR/bin/dpkg-query"
  cat >"$FIXTURE/machine-tools/a.sh" <<'EOF'
case "$1" in
  install) echo syspkgmgr:already-installed ;;
  config) echo configured >>"$TRACE" ;;
esac
EOF
  if bash "$FIXTURE/instantiate"; then fail 'metadata failure hidden'; fi
  grep -q '^configured$' "$TRACE" || fail 'installed requirement incorrectly blocked configuration'
  if grep -q '^apt-get install' "$TRACE"; then fail 'installed package was reinstalled'; fi
}

test_case 'maintenance: Python creates Monty before using it as uv working directory' test_maintenance_python_creates_fresh_monty_directory
test_case 'maintenance: stale metadata preserves installed requirements' test_maintenance_stale_metadata_allows_installed_requirements

test_maintenance_tmux_minimum_version() {
  local version output
  maintenance_fixture
  cp "$REPO_ROOT/machine-tools/tmux.sh" "$FIXTURE/machine-tools/"
  cat >"$TEST_TMPDIR/bin/tmux" <<'EOF'
#!/bin/sh
printf 'tmux %s\n' "$TMUX_TEST_VERSION"
EOF
  chmod +x "$TEST_TMPDIR/bin/tmux"
  for version in 3.8 3.10 4.0; do
    output="$(TMUX_TEST_VERSION="$version" bash "$FIXTURE/machine-tools/tmux.sh" config 2>&1)" || fail "$output"
  done
  for version in 3.6b 3.7c 3.8-rc3 next; do
    if output="$(TMUX_TEST_VERSION="$version" bash "$FIXTURE/machine-tools/tmux.sh" config 2>&1)"; then
      fail "unsupported tmux version accepted: $version"
    fi
    [[ "$output" == *'tmux 3.8 or newer required'* ]] || fail "missing version diagnostic: $output"
    if TMUX_TEST_VERSION="$version" bash "$FIXTURE/machine-tools/tmux.sh" install >"$TEST_TMPDIR/install-output" 2>&1; then
      fail "installation skipped the tmux minimum version: $version"
    fi
  done
}

test_case 'maintenance: tmux requires stable 3.8 or newer' test_maintenance_tmux_minimum_version

test_shell_function_layout() {
  maintenance_fixture
  local output
  export XDG_DATA_HOME="$HOME/custom data"
  mkdir -p "$HOME/.local/share/zsh" "$HOME/.config/myconfigs" "$XDG_DATA_HOME/zsh/functions"
  ln -s "$REPO_ROOT/home/.local/share/zsh/functions" "$HOME/.local/share/zsh/functions"
  ln -s "$REPO_ROOT/home/.local/bin" "$HOME/.local/bin"
  : >"$HOME/.config/myconfigs/pam.sh"
  printf 'print custom\n' >"$XDG_DATA_HOME/zsh/functions/example"
  output="$(PATH=/usr/bin:/bin zsh -dfc '
    source "$1"
    example
    samefile "$1" "$1"
    whence -w nvim-tmux
    pamreq --invalid 2>/dev/null
    print "survived $?"
  ' _ "$REPO_ROOT/home/.config/zsh/toolshinits.zsh")"
  assert_eq $'custom\nyes\nnvim-tmux: command\nsurvived 1' "$output"
}
test_case 'maintenance: shell function layout separates executable commands' test_shell_function_layout
