## named directories
hash -d Code=~/Code
hash -d homebrew=$HOMEBREW_PREFIX
hash -d portables=$PORTABLES
hash -d omz=$ZSH
hash -d cfg=~/.config
hash -d nvimcfg=~/.config/nvim

[[ -f $PPORTABLES/.named-dirs.zsh ]] && . $PPORTABLES/.named-dirs.zsh
