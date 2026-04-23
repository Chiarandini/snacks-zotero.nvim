-- Minimal runtime bootstrap for `nvim --headless -u tests/minimal_init.lua`.
-- Assumes sqlite.lua and snacks.nvim are installed under ~/.local/share/nvim/lazy.
-- Fails loudly if either is missing.

local function prepend(path)
  vim.opt.runtimepath:prepend(path)
end

local HOME = os.getenv('HOME')
local LAZY = HOME .. '/.local/share/nvim/lazy'

-- Plugin under test: resolve relative to this file, no matter where it's run from.
local this_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
local plugin_root = vim.fn.fnamemodify(this_dir, ':h')
prepend(plugin_root)

-- Dependencies.
prepend(LAZY .. '/sqlite.lua')
prepend(LAZY .. '/snacks.nvim')

-- sqlite.lua: disable its buggy version check if running under headless.
vim.g.sqlite_clib_path = vim.g.sqlite_clib_path or nil
