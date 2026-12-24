case ":${PATH}:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

if [[ -f "$HOME/.local/opt/google-cloud-sdk/path.bash.inc" ]]; then
  OMB_PLUGIN_GCLOUD_HOME="$HOME/.local/opt/google-cloud-sdk"
  . "$OMB_PLUGIN_GCLOUD_HOME/path.bash.inc"
fi

# Enable the subsequent settings only in interactive sessions
case $- in
  *i*) ;;
    *) return;;
esac

if [ -z "$HOME" ]; then
  HOME=~
fi

export OSH="$HOME/.oh-my-bash"

OSH_THEME="random"

completions=(
  git
  gh
  npm
  nvm
  pip
  pip3
  ssh
  system
  terraform
  tmux
  uv
)

plugins=(
  brew
  colored-man-pages
  fzf
  gcloud
  git
  goenv
  golang
  npm
  nvm
  starship
  zoxide
)

source "$OSH"/oh-my-bash.sh
source ~/.aliases.sh
