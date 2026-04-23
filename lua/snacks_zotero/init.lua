-- snacks-zotero.nvim
-- Snacks.picker port of telescope-zotero.nvim.
-- Behavior parity: identical config schema, entry formatting, attachment
-- opener, and insert-citation flow — only the picker backend changed.

local bib = require('snacks_zotero.bib')
local database = require('snacks_zotero.database')

local M = {}

---@class Zotero.Configuration
---@field zotero_db_path string File path to Zotero SQLite database
---@field better_bibtex_db_path string File path to BetterBibTeX SQLite database
---@field zotero_storage_path string File path to Zotero's Storage directory
---@field pdf_opener string|nil Program to use for opening PDFs
---@field picker Zotero.Picker.Configuration Configuration for the picker
---@field ft Zotero.FileType[] Table with filetype configuration
---@field collection string? Name of a Zotero collection to scope the picker to

---@class Zotero.Picker.Configuration
---@field with_icons boolean Whether the picker uses NerdFont icons
---@field hlgroups Zotero.Picker.Highlights Highlight groups for picker elements

---@class Zotero.Picker.Highlights
---@field icons string Highlight group used for icons
---@field author_year string Highlight group used for author/year
---@field title string Highlight group used for title

---@class Zotero.FileType
---@field insert_key_formatter function Function that formats the entry to insert
---@field locate_bib string|function File path or function that locates reference bib file

---@type Zotero.Configuration
local DEFAULT_CONFIG = {
  zotero_db_path = '~/Zotero/zotero.sqlite',
  better_bibtex_db_path = '~/Zotero/better-bibtex.sqlite',
  zotero_storage_path = '~/Zotero/storage',
  pdf_opener = nil,
  collection = nil,
  picker = {
    with_icons = true,
    hlgroups = {
      icons = 'SpecialChar',
      author_year = 'Comment',
      title = 'Title',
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

M.config = DEFAULT_CONFIG

---@param opts Zotero.Configuration User configuration
M.setup = function(opts)
  M.config = vim.tbl_deep_extend('force', DEFAULT_CONFIG, opts or {})

  vim.api.nvim_create_user_command('SnacksZotero', function()
    M.picker()
  end, { desc = 'Open Zotero citation picker (Snacks)' })
end

-- ─── Attachment / URL helpers ──────────────────────────────────────────────

---Gets available attachments for a Zotero bibliography item.
---@param item table Zotero bibliography item
local function get_attachment_options(item)
  local options = {}
  if item.attachment and item.attachment.path then
    table.insert(options, {
      type = 'pdf',
      path = item.attachment.path,
      link_mode = item.attachment.link_mode,
    })
  end
  if item.DOI then
    table.insert(options, { type = 'doi', url = 'https://doi.org/' .. item.DOI })
  end
  table.insert(options, { type = 'zotero', key = item.key })
  return options
end

---Opens a URL / file with the platform opener (or `pdf_opener` when filetype == 'pdf').
---@param url string
---@param filetype string|nil
local function open_url(url, filetype)
  local open_cmd
  if filetype == 'pdf' and M.config.pdf_opener then
    vim.notify('[snacks_zotero] Opening PDF with: ' .. M.config.pdf_opener .. ' ' .. vim.fn.shellescape(url), vim.log.levels.INFO)
    vim.fn.jobstart({ M.config.pdf_opener, url }, { detach = true })
    return
  elseif vim.fn.has('win32') == 1 then
    open_cmd = 'start'
  elseif vim.fn.has('macunix') == 1 then
    open_cmd = 'open'
  else
    open_cmd = 'xdg-open'
  end
  vim.notify('[snacks_zotero] Opening URL with: ' .. open_cmd .. ' ' .. vim.fn.shellescape(url), vim.log.levels.INFO)
  vim.fn.jobstart({ open_cmd, url }, { detach = true })
end

local function open_in_zotero(item_key)
  open_url('zotero://select/library/items/' .. item_key)
end

---Opens attachments for a Zotero bibliography item.
---@param item table
local function open_attachment(item)
  local options = get_attachment_options(item)

  local function execute_option(choice)
    if not choice then return end
    if choice.type == 'pdf' then
      local file_path = choice.path
      if choice.link_mode == 1 then -- 1 == stored file
        local zotero_storage = vim.fn.expand(M.config.zotero_storage_path)
        file_path = file_path:gsub('^storage:', '')
        local search_path = zotero_storage .. '/*/' .. file_path
        local matches = vim.fn.glob(search_path, true, true)
        if #matches > 0 then
          file_path = matches[1]
        else
          vim.notify('[snacks_zotero] File not found: ' .. search_path, vim.log.levels.ERROR)
          return
        end
      end
      vim.notify('[snacks_zotero] Attempting to open PDF: ' .. file_path, vim.log.levels.INFO)
      open_url(file_path, 'pdf')
    elseif choice.type == 'doi' then
      vim.ui.open(choice.url)
    elseif choice.type == 'zotero' then
      open_in_zotero(choice.key)
    end
  end

  if #options == 1 then
    execute_option(options[1])
  elseif #options > 1 then
    vim.ui.select(options, {
      prompt = 'Choose action:',
      format_item = function(option)
        if option.type == 'pdf' then return 'Open PDF' end
        if option.type == 'doi' then return 'Open DOI link' end
        if option.type == 'zotero' then return 'Open in Zotero' end
        return tostring(option.type)
      end,
    }, execute_option)
  else
    vim.notify('[snacks_zotero] No attachments or links available for this item', vim.log.levels.INFO)
  end
end

-- ─── Database / entry helpers ──────────────────────────────────────────────

local function get_items(collection)
  local ok = database.connect(M.config)
  if ok then
    return database.get_items(collection)
  end
  return {}
end

local function extract_year(date)
  local year = date:match('(%d%d%d%d)')
  if year ~= nil then return year end
  return ' ¿? '
end

---Insert a citation entry at the cursor and append it to the bib file.
---@param item table Zotero bibliography item
---@param insert_key_fn function
---@param locate_bib_fn function|string
local function insert_entry(item, insert_key_fn, locate_bib_fn)
  local citekey = item.citekey
  local insert_key = insert_key_fn(citekey)
  vim.api.nvim_put({ insert_key }, '', false, true)

  local bib_path
  if type(locate_bib_fn) == 'string' then
    bib_path = locate_bib_fn
  elseif type(locate_bib_fn) == 'function' then
    bib_path = locate_bib_fn()
  end
  if bib_path == nil then
    vim.notify_once('[snacks_zotero] Could not find a bibliography file', vim.log.levels.WARN)
    return
  end
  bib_path = vim.fn.expand(bib_path)

  local ok, lines = pcall(io.lines, bib_path)
  if not ok then
    if vim.fn.confirm("Bibliography file missing. Create '" .. bib_path .. "'?", '&Yes\n&No', 1) == 1 then
      vim.fn.writefile({}, bib_path)
      lines = io.lines(bib_path)
    else
      return
    end
  end

  for line in lines do
    if string.match(line, '^@') and string.match(line, citekey) then
      return
    end
  end

  local bib_entry = bib.entry_to_bib_entry({ value = item })
  local file = io.open(bib_path, 'a')
  if file == nil then
    vim.notify('[snacks_zotero] Could not open ' .. bib_path .. ' for appending', vim.log.levels.ERROR)
    return
  end
  file:write(bib_entry)
  file:close()
  vim.notify('[snacks_zotero] Wrote ' .. citekey .. ' to ' .. bib_path, vim.log.levels.INFO)
end

-- ─── Item builder ──────────────────────────────────────────────────────────

---Pad `s` with spaces on the left to reach `width` columns (display cells).
---Falls back to string.len if vim.fn.strdisplaywidth is unavailable.
local function pad_left(s, width)
  local cur = (vim.fn and vim.fn.strdisplaywidth and vim.fn.strdisplaywidth(s)) or #s
  if cur >= width then return s end
  return string.rep(' ', width - cur) .. s
end

---Build one Snacks item from a raw Zotero entry.
---@param pre_entry table
---@return table snacks_item
local function make_item(pre_entry)
  local creators = pre_entry.creators or {}
  local author = creators[1] or {}
  local last_name = author.lastName or 'NA'
  local year = pre_entry.year or pre_entry.date or 'NA'
  year = extract_year(year)
  pre_entry.year = year

  local options = get_attachment_options(pre_entry)
  local empty_icon = ' '
  local icon_tbl = { empty_icon, empty_icon, empty_icon }
  for _, opt in ipairs(options) do
    if opt.type == 'zotero' then
      icon_tbl[1] = M.config.picker.with_icons and '' or 'Z'
    elseif opt.type == 'doi' then
      icon_tbl[2] = M.config.picker.with_icons and '󰖟' or 'D'
    elseif opt.type == 'pdf' then
      icon_tbl[3] = M.config.picker.with_icons and '󰈙' or 'P'
    end
  end
  local icon = table.concat(icon_tbl, '')

  local author_year = last_name .. ', ' .. year
  local title = pre_entry.title or ''
  local citekey = pre_entry.citekey or ''

  -- Generate the bib entry once at build time — cheap enough, and it makes
  -- the picker's text-preview trivial (no handler required).
  local preview_text = bib.entry_to_bib_entry({ value = pre_entry })

  return {
    -- searchable blob seen by the fuzzy matcher
    text = string.format('%s %s %s %s', last_name, year, title, citekey),
    -- Snacks text preview: renders in the preview window, highlighted as bibtex.
    preview = { text = preview_text, ft = 'bibtex' },
    _entry = pre_entry,
    _icon = icon,
    _author_year = author_year,
    _title = title,
  }
end

-- ─── Picker ────────────────────────────────────────────────────────────────

---Main entry point. Opens the Snacks picker against the Zotero library.
---@param opts table|nil Overrides merged on top of M.config for this call
M.picker = function(opts)
  opts = opts or {}

  local ok, Snacks = pcall(require, 'snacks')
  if not ok or not Snacks.picker then
    vim.notify(
      '[snacks_zotero] snacks.nvim is not available. Install folke/snacks.nvim.',
      vim.log.levels.ERROR
    )
    return
  end

  local ft_options = M.config.ft[vim.bo.filetype] or M.config.ft.default --[[@as Zotero.FileType]]
  local collection = opts.collection or M.config.collection

  local raw_items = get_items(collection)
  local items = {}
  for _, pre_entry in ipairs(raw_items) do
    table.insert(items, make_item(pre_entry))
  end

  if #items == 0 then
    vim.notify('[snacks_zotero] No Zotero items found.', vim.log.levels.WARN)
    return
  end

  -- Column widths mirror telescope's entry_display: icons (3), author/year (24),
  -- title (remaining).
  local function format_item(item, _picker)
    local hl = M.config.picker.hlgroups
    return {
      { item._icon,                       hl.icons },
      { ' ' },
      { pad_left(item._author_year, 24),  hl.author_year },
      { ' ' },
      { item._title,                      hl.title },
    }
  end

  local function confirm(picker, item)
    picker:close()
    if not item or not item._entry then return end
    insert_entry(item._entry, ft_options.insert_key_formatter, ft_options.locate_bib)
  end

  local function open_selected(picker, item)
    if not item or not item._entry then return end
    picker:close()
    open_attachment(item._entry)
  end

  Snacks.picker({
    title   = 'Zotero library',
    items   = items,
    format  = format_item,
    -- Use the per-item `preview = { text, ft }` source rather than the
    -- default file previewer. Without this, snacks reports
    -- "Item has no `file`" at the top of every preview.
    preview = 'preview',
    confirm = confirm,
    actions = {
      zotero_open_attachment = open_selected,
    },
    win = {
      input = {
        keys = {
          ['<C-o>'] = { 'zotero_open_attachment', mode = { 'i', 'n' } },
          ['o']     = { 'zotero_open_attachment', mode = { 'n' } },
        },
      },
    },
  })
end

-- ─── Internal exports (for tests) ──────────────────────────────────────────

M._internal = {
  make_item = make_item,
  get_attachment_options = get_attachment_options,
  extract_year = extract_year,
  pad_left = pad_left,
}

return M
