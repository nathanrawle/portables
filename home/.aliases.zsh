[[ -s ~/.aliases.sh ]] && . ~/.aliases.sh

alias -g andyes='&& print yes'
alias -g orno='|| print no'
alias -g istrue='andyes orno'

# pipe shortcuts
alias -g H='| head'
alias -g T='| tail'
alias -g F='| tail -F'
alias -g G='| egrep'
alias -g Gi='G -i'
alias -g L='| less'
alias -g M='| more'

if [[ $(uname -s) == 'Darwin' ]]; then
  alias -g C='| clipcopy'
fi

# redirects
alias -g DN='/dev/null'
alias -g 1DN='>/dev/null'
alias -g 2DN='2>/dev/null'
alias -g XDN='&>/dev/null'

# zsh-autocomplete
alias hisb="zstyle -t ':autocomplete:*' default-context '' && zstyle ':autocomplete:*' default-context history-incremental-search-backward || zstyle ':autocomplete:*' default-context ''"

# Toggle the Ghostty dashboard for all managed Codex and Claude windows.
alias taw-agents='"$HOME/.zfuns/taw-agent-dashboard" toggle'

# gcloud config
alias gconf='() {
  if [[ -z $1 ]]; then
    gcloud config list
  else
    case $1 in
      get|set|unset) gcloud config $@ ;;
      *) gcloud config configurations $@ ;;
    esac
  fi
}'

# gcloud auth
alias gal='() { if [[ $1 = lgwf ]]; then gal-lgwf; elif [[ $1 = lg ]]; then gal-lg; elif [[ $1 = su ]]; then gal-su; else gal-lb; fi }'
alias gadl='() { if [[ $1 = lgwf ]]; then gadl-lgwf; elif [[ $1 = lg ]]; then gadl-lg; elif [[ $1 = su ]]; then gadl-su; else gadl-lb; fi }'
# Clear the old alias so existing shells can reload this definition.
if (( $+aliases[glogin] )); then
  unalias glogin
fi
glogin() {
  local config=${1:-lb}
  case "$config" in
    lb|lg|lgwf|su) ;;
    *)
      print -ru2 -- "glogin: unsupported configuration: $config (expected lb, lg, lgwf, or su)"
      return 2
      ;;
  esac

  # The optional project lookup can ask for credentials before the login helper runs.
  gcloud config configurations activate "$config" --quiet || return
  # An environment override or another shell can supersede the on-disk activation.
  local -x CLOUDSDK_ACTIVE_CONFIG_NAME="$config"
  case "$config" in
    lb) glogin-lb ;;
    lg) glogin-lg ;;
    lgwf) glogin-lgwf ;;
    su) glogin-su ;;
  esac
}

