_tmux_pane_title_preexec() {
  emulate -L zsh
  [[ -n ${TMUX-} ]] || return 0

  # Split simple command text on whitespace. Only sudo's user options consume a word.
  local word command_name='' sudo_state=''
  for word in ${=1}; do
    if [[ $sudo_state == username ]]; then
      sudo_state=options
      continue
    fi
    case $word in
      sudo) sudo_state=options ;;
      -u|--user) [[ $sudo_state == options ]] && sudo_state=username ;;
      ssh|mosh|rake|--) sudo_state='' ;;
      *=*|-*) continue ;;
      *) command_name=$word; break ;;
    esac
  done

  command_name="${command_name//[[:cntrl:]]/}"
  [[ -n $command_name ]] || return 0

  print -rn -- $'\e]2;'"$command_name"$'\e\\'
}

_tmux_pane_title_precmd() {
  emulate -L zsh
  [[ -n ${TMUX-} ]] || return 0

  print -rn -- $'\e]2;\e\\'
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _tmux_pane_title_preexec
add-zsh-hook precmd _tmux_pane_title_precmd
