-- Highlight when yanking (copying) text
vim.api.nvim_create_autocmd("TextYankPost", {
  desc = "Highlight when yanking (copying) text",
  group = vim.api.nvim_create_augroup("kickstart-highlight-yank", { clear = true }),
  callback = function()
    vim.hl.on_yank()
  end,
})

-- Open netrw when starting `nvim` with no file args (i.e. `nvim`), in the current cwd.
-- Does NOT interfere with: `nvim file`, `nvim dir`, piped stdin, dashboards, special buffers, etc.
local my_augroup = vim.api.nvim_create_augroup("my-autocommands", { clear = true })
vim.api.nvim_create_autocmd("VimEnter", {
  desc = "Open NetRW by default when nvim is called without arguments",
  group = my_augroup,
  callback = function()
    -- Don't interfere if files/args were provided.
    if vim.fn.argc() ~= 0 then
      return
    end

    -- Don't interfere with piped input / `nvim -` style use.
    -- When stdin has content, the current buffer won't be "empty".
    if vim.fn.line2byte("$") ~= -1 then
      return
    end

    local buf = vim.api.nvim_get_current_buf()

    -- Only act on a normal, unnamed, unmodified empty buffer.
    if vim.bo[buf].buftype ~= "" then
      return
    end
    if vim.api.nvim_buf_get_name(buf) ~= "" then
      return
    end
    if vim.bo[buf].modified then
      return
    end
    if vim.api.nvim_buf_line_count(buf) ~= 1 then
      return
    end
    if vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= "" then
      return
    end

    -- Optional: if you use dashboards, this prevents fighting them in edge cases
    -- where they didn't set buftype but did set filetype.
    if vim.bo[buf].filetype ~= "" then
      return
    end

    vim.cmd("silent! Explore")
  end,
})

-- Stable callbacks distinguish our temporary mappings from user replacements.
local paging = {
  d = { key = function() return "<C-D>" end, desc = "Half-page down" },
  u = { key = function() return "<C-U>" end, desc = "Half-page up" },
}

local function update_paging()
  for lhs, page in pairs(paging) do
    local mapping = vim.fn.maparg(lhs, "n", false, true)
    if not vim.bo.modifiable and mapping.buffer ~= 1 then
      vim.keymap.set("n", lhs, page.key, { buffer = true, expr = true, silent = true, desc = page.desc })
    elseif mapping.buffer == 1 and vim.bo.modifiable and mapping.callback == page.key then
      vim.keymap.del("n", lhs, { buffer = true })
    end
  end
end

vim.api.nvim_create_autocmd("BufEnter", { group = my_augroup, callback = update_paging })
vim.api.nvim_create_autocmd("OptionSet", {
  group = my_augroup,
  pattern = "modifiable",
  callback = update_paging,
})

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = my_augroup,
  desc = "Rotate lsp log files when large",
  callback = function()
    local path = vim.lsp.log.get_filename()

    -- file size via Vimscript function (works everywhere Neovim does)
    local size = vim.fn.getfsize(path)
    if size > 50 * 1024 * 1024 then
      local date = os.date("%Y-%m-%d")
      local rotated = path .. "." .. date
      -- rename() returns 0 on success, non-zero on failure
      vim.fn.rename(path, rotated)
    end
  end,
})
