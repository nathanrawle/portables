export MACHINE=${${HOST%%.*}:-${(%):-%m}}
machine="${MACHINE:l}"
source ~/."$machine".env \
|| echo "No environment found for $MACHINE. Run the instantiation script."

source ~/.config/zsh/zstyles
source ~/.config/zsh/toolshinits.zsh
source ~/.config/zsh/omz-config.zsh
source "$ZSH"/oh-my-zsh.sh
# oh-my-zsh may read zstyles during setup, but also override them, so I have to source
# styles before *and* after:
source ~/.config/zsh/zstyles # undo any mods made by omz
command -v opencode >/dev/null 2>&1 && source ~/.config/zsh/opencode-completions.zsh
source ~/.config/zsh/zsh-plugin-inits.zsh
source ~/.config/zsh/aliases.zsh
source ~/.config/zsh/keybinds.zsh
source ~/.config/zsh/named-dirs.zsh
source ~/.config/zsh/fin.zsh
[[ -r ~/.config/zsh/tmux-pane-titles.zsh ]] && source ~/.config/zsh/tmux-pane-titles.zsh
source ~/.config/zsh/zsh-syntax-highlighting.zsh

# Anything below this comment has been added by a wayward shell command and will be
# dealt with appropriately in due course. LOOKING AT YOU TERRAFORM 👀
