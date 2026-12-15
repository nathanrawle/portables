#!/usr/bin/env bash

. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/lib/maintenance.bash" || exit 1
tool_init "$@"

[[ -n "${OS-}" ]] || OS="$(uname -s)"
case "$1" in
  install)
    [[ "$OS" = Linux ]] && exit 0
    command -v terraform >/dev/null 2>&1 || echo "syspkgmgr:terraform"
    ;;
  # Terraform ignores plugin_cache_dir from home/.terraformrc unless the directory exists.
  config) mkdir -p "$HOME/.terraform.d/plugin-cache" ;;
esac
