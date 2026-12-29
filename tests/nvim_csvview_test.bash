#!/usr/bin/env bash

test_csvview_keeps_requesting_buffer() {
  command -v nvim >/dev/null || skip_test 'nvim unavailable'

  cat > "$TEST_TMPDIR/csvview.lua" <<'LUA'
local api = vim.api
local enabled = {}
package.loaded.csvview = {
  setup = function() end,
  is_enabled = function() return false end,
  enable = function(buf)
    table.insert(enabled, buf == 0 and api.nvim_get_current_buf() or buf)
  end,
}

local csv = api.nvim_get_current_buf()
vim.bo.filetype = "csv"
local spec = dofile(arg[1])
spec.config(nil, spec.opts)
assert(vim.b[csv].csvview_auto_enable_pending)
api.nvim_exec_autocmds("FileType", { pattern = "csv" })

local tsv = api.nvim_create_buf(true, false)
api.nvim_set_current_buf(tsv)
vim.bo.filetype = "tsv"
local deleted = api.nvim_create_buf(true, false)
vim.bo[deleted].filetype = "csv"
assert(vim.b[deleted].csvview_auto_enable_pending)
api.nvim_buf_delete(deleted, { force = true })

local lua = api.nvim_create_buf(true, false)
api.nvim_set_current_buf(lua)
vim.bo.filetype = "lua"
local drained = false
vim.schedule(function() drained = true end)
assert(vim.wait(1000, function() return drained end))
assert(vim.deep_equal(enabled, { csv, tsv }), vim.inspect(enabled))
assert(vim.b[csv].csvview_auto_enable_pending == nil)
assert(vim.b[tsv].csvview_auto_enable_pending == nil)
LUA

  env -i HOME="$TEST_TMPDIR" PATH="$PATH" nvim --headless -u NONE -i NONE \
    -l "$TEST_TMPDIR/csvview.lua" "$REPO_ROOT/home/.config/nvim/lua/lazynvim/plugins/csvview.lua"
}

test_case "csvview: deferred auto-enable stays with the requesting buffer" \
  test_csvview_keeps_requesting_buffer
