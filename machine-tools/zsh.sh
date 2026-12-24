#!/usr/bin/env bash

. "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/lib/maintenance.bash" || exit 1
tool_init "$@"

case "$1" in
  install) command -v zsh >/dev/null 2>&1 || echo syspkgmgr:zsh ;;
  config)
    require_commands zsh git
    clone_missing https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
    require_files "$HOME/.oh-my-zsh/oh-my-zsh.sh"
    zmv="$(zsh -fc 'for dir in $fpath; do if [[ -r "$dir/zmv" ]]; then print -r -- "$dir/zmv"; break; fi; done')"
    require_files "$zmv"
    if [[ ! -d "$HOME/.local/share/zsh/functions" ]]; then
      require_external_destination "$HOME/.local/share/zsh/functions/zcp"
      mkdir -p "$HOME/.local/share/zsh/functions"
    fi
    for name in zcp zln; do
      destination="$HOME/.local/share/zsh/functions/$name"
      managed=0
      if [[ ! -e "$destination" && ! -L "$destination" ]]; then
        managed=1
      elif [[ -L "$destination" ]]; then
        target="$(readlink "$destination")"
        if [[ "$target" = "$PORTABLE_HOME/.local/share/zsh/functions/$name" ]]; then
          managed=1
        elif [[ ! -e "$destination" && "$target" = */share/zsh/*/functions/zmv ]]; then
          managed=1
        fi
      fi
      if [[ "$managed" = 1 ]]; then
        if require_external_destination "$HOME/.local/share/zsh/functions/$name"; then
          ln -sfn "$zmv" "$destination" || failure "function $name"
        else
          failure "function $name destination is inside repository"
        fi
      elif [[ ! -e "$destination" ]]; then
        failure "broken function link: $destination"
      fi
    done
    finish
    ;;
esac
