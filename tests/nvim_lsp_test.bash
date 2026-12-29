#!/usr/bin/env bash

test_nvim_lsp_highlights() {
  command -v nvim >/dev/null || skip_test 'nvim unavailable'

  cat >"$TEST_TMPDIR/highlights.lua" <<'LUA'
local api = vim.api
local function noop() end
package.loaded["blink.cmp"] = { get_lsp_capabilities = function() return {} end }
package.loaded["mason-tool-installer"] = { setup = noop }
package.loaded["mason-lspconfig"] = { setup = noop }
package.loaded["telescope.builtin"] = setmetatable({}, { __index = function() return noop end })
vim.lsp.config = noop

local first, other = api.nvim_get_current_buf(), api.nvim_create_buf(true, false)
local attached = { [first] = {}, [other] = {} }
local clients = {}
vim.lsp.get_client_by_id = function(id) return clients[id] end
vim.lsp.get_clients = function(opts) return vim.tbl_values(attached[opts.bufnr] or {}) end

local function attach(buf, id, capable)
  local client = { id = id }
  function client.supports_method(self, method, bufnr)
    if self ~= client then method, bufnr = self, method.bufnr end
    return capable and bufnr == buf and method == vim.lsp.protocol.Methods.textDocument_documentHighlight
  end
  clients[id], attached[buf][id] = client, client
  api.nvim_exec_autocmds("LspAttach", { buffer = buf, data = { client_id = id } })
end

local function detach(id)
  -- The departing client can still appear in get_clients during LspDetach.
  api.nvim_exec_autocmds("LspDetach", { buffer = first, data = { client_id = id } })
  attached[first][id] = nil
end

local highlights, clears = 0, {}
vim.lsp.buf.document_highlight = function() highlights = highlights + 1 end
vim.lsp.buf.clear_references = function() table.insert(clears, api.nvim_get_current_buf()) end
dofile(arg[1])[2].config()

local function check(buf, count)
  for _, event in ipairs({ "CursorHold", "CursorHoldI", "CursorMoved", "CursorMovedI" }) do
    highlights, clears = 0, {}
    api.nvim_exec_autocmds(event, { buffer = buf })
    local calls = event:match("^CursorHold") and highlights or #clears
    assert(calls == count, ("%s expected %d calls, got %d"):format(event, count, calls))
  end
  clears = {}
end

attach(first, 1, true)
attach(first, 2, true)
attach(first, 3, false)
attach(other, 4, true)
check(first, 1)
detach(3)
assert(#clears == 0)
check(first, 1)
detach(1)
assert(#clears == 0)
check(first, 1)
attach(first, 5, false)
api.nvim_set_current_buf(other)
detach(2)
assert(vim.deep_equal(clears, { first }), "clear references only in the detached buffer")
check(first, 0)
detach(5)
assert(#clears == 0)
check(other, 1)
LUA

  env -i PATH="$PATH" HOME="$TEST_TMPDIR" nvim --headless -u NONE -i NONE \
    -l "$TEST_TMPDIR/highlights.lua" "$REPO_ROOT/home/.config/nvim/lua/lazynvim/plugins/lsp-configs.lua"
}

test_case "nvim: retain one highlight callback set until the last capable client detaches" \
  test_nvim_lsp_highlights
