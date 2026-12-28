return {
  {
    "folke/tokyonight.nvim",
    priority = 1000,
    lazy = (vim.g.default_colorscheme ~= "tokyonight"),
    config = (vim.g.default_colorscheme == "tokyonight") and function()
      vim.cmd.colorscheme("tokyonight-night")
    end or nil,
  },
  {
    "catppuccin/nvim",
    name = "catppuccin",
    priority = 1000,
    lazy = (vim.g.default_colorscheme ~= "catppuccin"),
    config = (vim.g.default_colorscheme == "catppuccin") and function()
      vim.cmd.colorscheme("catppuccin")
    end or nil,
  },
  {
    "rose-pine/neovim",
    name = "rose-pine",
    priority = 1000,
    lazy = (vim.g.default_colorscheme ~= "rose-pine"),
    config = (vim.g.default_colorscheme == "rose-pine") and function()
      vim.cmd.colorscheme("rose-pine")
    end or nil,
  },
}
