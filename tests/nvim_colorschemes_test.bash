#!/usr/bin/env bash

test_nvim_startup_colorschemes() {
  command -v nvim >/dev/null || skip_test 'nvim unavailable'

  cat >"$TEST_TMPDIR/themes.lua" <<'LUA'
local function check(selection, plugin, scheme)
  vim.g.default_colorscheme = selection
  local eager, commands = {}, {}
  vim.cmd.colorscheme = function(name)
    table.insert(commands, name)
  end

  for _, spec in ipairs(dofile(arg[1])) do
    if spec.lazy then
      assert(spec.config == nil, selection .. ": unexpected config for " .. spec[1])
    else
      table.insert(eager, spec[1])
      spec.config()
    end
  end
  assert(vim.deep_equal(eager, { plugin }), selection .. ": eager plugins " .. vim.inspect(eager))
  assert(vim.deep_equal(commands, { scheme }), selection .. ": commands " .. vim.inspect(commands))
end

check("tokyonight", "folke/tokyonight.nvim", "tokyonight-night")
check("catppuccin", "catppuccin/nvim", "catppuccin")
check("rose-pine", "rose-pine/neovim", "rose-pine")
LUA

  env -i HOME="$TEST_TMPDIR" PATH="$PATH" nvim --headless -u NONE -i NONE -n \
    -l "$TEST_TMPDIR/themes.lua" "$REPO_ROOT/home/.config/nvim/lua/lazynvim/plugins/colorschemes.lua"
}

test_case "Neovim: eagerly configure only the selected colorscheme" test_nvim_startup_colorschemes
