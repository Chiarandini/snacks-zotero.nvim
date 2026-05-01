-- Run via `:checkhealth snacks_zotero`.

local M = {}

local function check_lua_dep(name, install_hint)
  local ok = pcall(require, name)
  if ok then
    vim.health.ok(('`%s` is loadable'):format(name))
  else
    vim.health.error(('`%s` is not loadable'):format(name), install_hint)
  end
end

local function check_readable(label, path, level, install_hint)
  if path == nil or path == '' then
    vim.health[level](label .. ' is not configured')
    return
  end
  local expanded = vim.fn.expand(path)
  if vim.fn.filereadable(expanded) == 1 then
    vim.health.ok(('%s exists at `%s`'):format(label, expanded))
  else
    local msg = ('%s not readable at `%s`'):format(label, expanded)
    vim.health[level](msg, install_hint)
  end
end

function M.check()
  vim.health.start('snacks-zotero')

  -- Neovim version
  if vim.fn.has('nvim-0.10') == 1 then
    vim.health.ok('Neovim >= 0.10')
  else
    vim.health.error('Neovim >= 0.10 is required')
  end

  -- Lua deps (hard)
  check_lua_dep('snacks',    'Add `folke/snacks.nvim` to your plugin manager.')
  check_lua_dep('sqlite.db', 'Add `kkharji/sqlite.lua` to your plugin manager.')

  -- snacks.picker subcomponent specifically (snacks ships subsystems opt-in)
  local ok_snacks, snacks = pcall(require, 'snacks')
  if ok_snacks then
    if type(snacks.picker) == 'function' or type(snacks.picker) == 'table' then
      vim.health.ok('`snacks.picker` is enabled')
    else
      vim.health.error(
        '`snacks.picker` is not enabled',
        'Pass `picker = { enabled = true }` to your `snacks.setup()` call.')
    end
  end

  -- Config / paths
  local cfg = require('snacks_zotero.config').get()
  check_readable('zotero.sqlite', cfg.zotero_db_path, 'error',
    'Install Zotero, or override `zotero_db_path` in setup({}).')
  check_readable('better-bibtex.sqlite', cfg.better_bibtex_db_path, 'warn',
    'Optional on Zotero 8 (citation keys are read from zotero.sqlite). '
      .. 'Required on Zotero 7 — install Better BibTeX from '
      .. 'https://retorque.re/zotero-better-bibtex/.')

  local storage = vim.fn.expand(cfg.zotero_storage_path or '')
  if storage ~= '' and vim.fn.isdirectory(storage) == 1 then
    vim.health.ok(('zotero storage directory at `%s`'):format(storage))
  else
    vim.health.warn(('zotero storage directory not found at `%s`'):format(storage),
      'Stored PDFs will not open until this path is correct.')
  end

  -- Optional pdf_opener
  if cfg.pdf_opener then
    if vim.fn.executable(cfg.pdf_opener) == 1 then
      vim.health.ok(('pdf_opener `%s` is on $PATH'):format(cfg.pdf_opener))
    else
      vim.health.warn(
        ('pdf_opener `%s` is not on $PATH'):format(cfg.pdf_opener),
        'PDFs will fall back to the platform opener until this is fixed.')
    end
  else
    vim.health.info('pdf_opener not set — PDFs will use the platform opener (open / xdg-open / start)')
  end
end

return M
