test_ghostty_opacity() {
  export HOME="$TEST_TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  local dir="$XDG_CONFIG_HOME/ghostty" i
  mkdir -p "$dir" "$HOME/bin"
  cp "$REPO_ROOT/home/.config/ghostty/config" "$dir/config"
  printf '#!/bin/sh\necho true\n' > "$HOME/bin/osascript"
  chmod +x "$HOME/bin/osascript"
  export PATH="$HOME/bin:$PATH"
  local adjust="$REPO_ROOT/home/.config/ghostty/adjust-opacity"
  "$adjust" down
  assert_eq 'background-opacity = 0.65' "$(cat "$dir/opacity.conf")"
  "$adjust" up
  assert_eq 'background-opacity = 0.70' "$(cat "$dir/opacity.conf")"
  for ((i=0; i<8; i++)); do "$adjust" up; done
  assert_eq 'background-opacity = 1.00' "$(cat "$dir/opacity.conf")"
  cmp "$dir/config" "$REPO_ROOT/home/.config/ghostty/config"
}

test_case 'Ghostty opacity steps persist separately and stop at full opacity' test_ghostty_opacity
