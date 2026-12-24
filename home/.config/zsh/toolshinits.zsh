# Load this before Oh My Zsh so its completion functions exist when compinit runs.
for zsh_autocomplete in \
  /opt/homebrew/share/zsh-autocomplete/zsh-autocomplete.plugin.zsh \
  /usr/local/share/zsh-autocomplete/zsh-autocomplete.plugin.zsh \
  /usr/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh \
  "${XDG_DATA_HOME:-$HOME/.local/share}/zsh-autocomplete/zsh-autocomplete.plugin.zsh"
do
  if [[ -r "$zsh_autocomplete" ]]; then
    source "$zsh_autocomplete"
    break
  fi
done
unset zsh_autocomplete

# Completion functions must be available before Oh My Zsh runs compinit.
for zsh_completions in \
  /opt/homebrew/share/zsh-completions \
  /usr/local/share/zsh-completions \
  "${XDG_DATA_HOME:-$HOME/.local/share}/portables/zsh/zsh-completions/src"
do
  [[ -d "$zsh_completions" ]] && fpath+=( "$zsh_completions" )
done
unset zsh_completions

export HOMEBREW_NO_ENV_HINTS=1
[[ -x /opt/homebrew/bin/brew ]] && eval "$(/opt/homebrew/bin/brew shellenv)"

[[ -f ~/.local/opt/google-cloud-sdk/path.zsh.inc ]] \
&& . ~/.local/opt/google-cloud-sdk/path.zsh.inc

[[ -f ~/.local/opt/google-cloud-sdk/completion.zsh.inc ]] \
&& . ~/.local/opt/google-cloud-sdk/completion.zsh.inc

command -v direnv >/dev/null 2>&1 && eval "$(direnv hook zsh)"
command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init zsh --no-cmd)"
command -v codex >/dev/null 2>&1 && eval "$(codex completion zsh)"

# NVM, npm, & node
export NVM_DIR="$HOME/.nvm"
function nvm() {
  if [[ -s "$NVM_DIR/nvm.sh" ]]; then
    unfunction nvm
    . "$NVM_DIR/nvm.sh"
    [[ -s "$NVM_DIR/bash_completion" ]] && . "$NVM_DIR/bash_completion"  # This loads nvm bash_completion
    nvm "$@"
  else
    print -u2 "nvm: could not find $NVM_DIR/nvm.sh"
    return 1
  fi
}
[[ -d "$HOME/.npm-global/bin" ]] && path+=( "$HOME/.npm-global/bin" )

# Go
[[ -d "/usr/local/go/bin" ]] && path+=( "/usr/local/go/bin" )
export GOPATH="${GOPATH:-$HOME/.local/share/go}"
export GOBIN="${GOBIN:-$HOME/.local/bin}"
export GOMODCACHE="${GOMODCACHE:-$HOME/.cache/go/mod}"
[[ "$GOBIN" != "$HOME/.local/bin" && -d "$GOBIN" ]] && path+=( "$GOBIN" )

# opencode
command -v opencode >/dev/null 2>&1 && . $HOME/.config/zsh/opencode-completions.zsh

# ~/.local
localbin=~/.local/bin
localscripts=~/.local/scripts
mkdir -p "$localbin"
mkdir -p "$localscripts"
path=( "$localbin" "$localscripts" $path )

# Portables mirrors ~/.local/share even when a custom data home is set.
for fundir in "${XDG_DATA_HOME:-$HOME/.local/share}/zsh/functions" \
              "$HOME/.local/share/zsh/functions"; do
  [[ -d "$fundir" && ${fpath[(Ie)$fundir]} == 0 ]] || continue
  fpath+=( "$fundir" )
  for fn in "$fundir"/*(N-.); do
    autoload -Uz -- "${fn:t}"
  done
done
unset fundir fn

# handy zsh functions
autoload -Uz zmv zcp zln

# This affects every invocation of `less` and makes it way better:
#   -i   case-insensitive search unless search string contains uppercase letters
#   -R   color
#   -F   exit if there is less than one page of content
#   -X   keep content on screen after exit
#   -M   show more info at the bottom prompt line
#   -x4  tabs are 4 instead of 8
#   -W   temporarily highlight the first new line after foreward movement
LESS='-iRFXMx4W'

export NVM_DIR PATH path fpath LESS
