-- snacks-zotero.nvim configuration.
-- setup() in init.lua calls apply(); the rest of the plugin calls get().

local bib = require('snacks_zotero.bib')

local M = {}

-- All fields are optional in user input — `apply()` deep-merges over defaults,
-- so callers can supply any subset.

---@class Zotero.Configuration
---@field zotero_db_path? string                File path to Zotero SQLite database
---@field better_bibtex_db_path? string         File path to BetterBibTeX SQLite database
---@field zotero_storage_path? string           File path to Zotero's Storage directory
---@field pdf_opener? string|nil                Program to use for opening PDFs
---@field collection? string                    Name of a Zotero collection to scope to
---@field picker? Zotero.Picker.Configuration   Picker UI configuration
---@field ft? table<string, Zotero.FileType>    Filetype-specific handlers
---@field validate_bib_entry? boolean           If true, refuse to append entries that fail a syntactic bib check

---@class Zotero.Picker.Configuration
---@field with_icons? boolean                   Whether the picker uses NerdFont icons
---@field hlgroups? Zotero.Picker.Highlights    Highlight groups for picker elements

---@class Zotero.Picker.Highlights
---@field icons? string                         Highlight group used for icons
---@field author_year? string                   Highlight group used for author/year
---@field title? string                         Highlight group used for title

---@class Zotero.FileType
---@field insert_key_formatter function        Formats the entry to insert at cursor
---@field locate_bib string|function           File path or finder function for the bib

---@type Zotero.Configuration
local defaults = {
  zotero_db_path        = '~/Zotero/zotero.sqlite',
  better_bibtex_db_path = '~/Zotero/better-bibtex.sqlite',
  zotero_storage_path   = '~/Zotero/storage',
  pdf_opener            = nil,
  collection            = nil,
  validate_bib_entry    = false,
  picker = {
    with_icons = true,
    hlgroups = {
      icons       = 'SpecialChar',
      author_year = 'Comment',
      title       = 'Title',
    },
  },
  ft = {
    quarto = {
      insert_key_formatter = function(citekey) return '@' .. citekey end,
      locate_bib = bib.locate_quarto_bib,
    },
    tex = {
      insert_key_formatter = function(citekey) return '\\cite{' .. citekey .. '}' end,
      locate_bib = bib.locate_tex_bib,
    },
    plaintex = {
      insert_key_formatter = function(citekey) return '\\cite{' .. citekey .. '}' end,
      locate_bib = bib.locate_tex_bib,
    },
    asciidoc = {
      insert_key_formatter = function(citekey) return 'cite:[' .. citekey .. ']' end,
      locate_bib = bib.locate_asciidoc_bib,
    },
    typst = {
      insert_key_formatter = function(citekey) return '@' .. citekey end,
      locate_bib = bib.locate_typst_bib,
    },
    org = {
      insert_key_formatter = function(citekey) return '[cite:@' .. citekey .. ']' end,
      locate_bib = bib.locate_org_bib,
    },
    default = {
      insert_key_formatter = function(citekey) return '@' .. citekey end,
      locate_bib = bib.locate_quarto_bib,
    },
  },
}

local current = vim.deepcopy(defaults)

---Apply user opts on top of defaults. Re-applies are idempotent — every call
---rebuilds from a fresh deepcopy of defaults so unsetting fields works.
---@param opts Zotero.Configuration?
function M.apply(opts)
  current = vim.tbl_deep_extend('force', vim.deepcopy(defaults), opts or {})
end

---@return Zotero.Configuration
function M.get()
  return current
end

---@return Zotero.Configuration
function M.defaults()
  return vim.deepcopy(defaults)
end

return M
