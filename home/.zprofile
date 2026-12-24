if [ -z "$HOME" ]; then
  HOME="$(realpath ~)"
fi

# Interactive shells set this in ~/.config/zsh/toolshinits.zsh.
if [[ ! -o interactive && ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
  path=("$HOME/.local/bin" $path)
fi
