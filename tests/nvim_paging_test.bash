#!/usr/bin/env bash

test_nvim_paging() {
  command -v nvim >/dev/null || skip_test 'nvim unavailable'

  env -i PATH="$PATH" HOME="$TEST_TMPDIR" nvim --headless -u NONE -i NONE -l - \
    "$REPO_ROOT/home/.config/nvim/lua/autocommands.lua" <<'LUA'
dofile(arg[1])
local buf = vim.api.nvim_get_current_buf()
local other = vim.api.nvim_create_buf(true, false)
local function reenter()
  vim.api.nvim_set_current_buf(other)
  vim.api.nvim_set_current_buf(buf)
end

local function assert_editable()
  assert(vim.fn.maparg("d", "n") == "", "delete still mapped")
  assert(vim.fn.maparg("u", "n") == "", "undo still mapped")
end

vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.fn["repeat"]({ "line" }, 100))
vim.cmd("noautocmd setlocal nomodifiable")
reenter()
vim.cmd("normal 5d")
assert(vim.fn.line(".") == 6)
vim.cmd("normal 5u")
assert(vim.fn.line(".") == 1)
vim.cmd("noautocmd setlocal modifiable")
reenter()
assert_editable()

vim.bo.modifiable = false
vim.cmd("normal 5d")
assert(vim.fn.line(".") == 6)
vim.bo.modifiable = true
assert_editable()

vim.keymap.set("n", "d", "dd", { buffer = buf })
vim.bo.modifiable = false
vim.keymap.set("n", "u", "<C-U>", { buffer = buf })
reenter()
vim.bo.modifiable = true
assert(vim.fn.maparg("d", "n") == "dd")
assert(vim.fn.maparg("u", "n") == "<C-U>")
LUA
}

test_case "Neovim: paging follows modifiable and preserves local mappings" test_nvim_paging
