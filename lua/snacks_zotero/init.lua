-- snacks-zotero.nvim
-- Snacks.picker port of telescope-zotero.nvim.
-- Behaviour parity: identical config schema, entry formatting, attachment
-- opener, and insert-citation flow — only the picker backend changed.
--
-- Setup is config-only — commands and <Plug> mappings live in
-- plugin/snacks_zotero.lua (auto-loaded). The implementation here stays
-- cold until the picker is actually invoked.

local bib      = require('snacks_zotero.bib')
local database = require('snacks_zotero.database')
local config   = require('snacks_zotero.config')

local M = {}

local function notify(msg, level)
  vim.notify('[snacks-zotero] ' .. msg, level or vim.log.levels.INFO)
end

---Apply user opts on top of defaults. Optional — the plugin works with
---defaults if `setup()` is never called.
---@param opts Zotero.Configuration?
function M.setup(opts)
  config.apply(opts)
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
  local cfg = config.get()
  local open_cmd
  if filetype == 'pdf' and cfg.pdf_opener then
    notify('Opening PDF with: ' .. cfg.pdf_opener .. ' ' .. vim.fn.shellescape(url))
    vim.fn.jobstart({ cfg.pdf_opener, url }, { detach = true })
    return
  elseif vim.fn.has('win32') == 1 then
    open_cmd = 'start'
  elseif vim.fn.has('macunix') == 1 then
    open_cmd = 'open'
  else
    open_cmd = 'xdg-open'
  end
  notify('Opening URL with: ' .. open_cmd .. ' ' .. vim.fn.shellescape(url))
  vim.fn.jobstart({ open_cmd, url }, { detach = true })
end

local function open_in_zotero(item_key)
  open_url('zotero://select/library/items/' .. item_key)
end

---Opens attachments for a Zotero bibliography item.
---@param item table
local function open_attachment(item)
  local cfg = config.get()
  local options = get_attachment_options(item)

  local function execute_option(choice)
    if not choice then return end
    if choice.type == 'pdf' then
      local file_path = choice.path
      if choice.link_mode == 1 then -- 1 == stored file
        local zotero_storage = vim.fn.expand(cfg.zotero_storage_path)
        file_path = file_path:gsub('^storage:', '')
        local search_path = zotero_storage .. '/*/' .. file_path
        local matches = vim.fn.glob(search_path, true, true)
        if #matches > 0 then
          file_path = matches[1]
        else
          notify('File not found: ' .. search_path, vim.log.levels.ERROR)
          return
        end
      end
      notify('Attempting to open PDF: ' .. file_path)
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
    notify('No attachments or links available for this item')
  end
end

-- ─── Database / entry helpers ──────────────────────────────────────────────

local function get_items(collection)
  local ok = database.connect(config.get())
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

---Escape Lua pattern magic characters so a citekey containing '.', '-', etc.
---is matched literally rather than interpreted as a pattern.
---@param s string
---@return string
local function lua_escape(s)
  return (s:gsub('[%(%)%.%%%+%-%*%?%[%]%^%$]', '%%%1'))
end

---True if `citekey` already has a bib entry among `lines` (a line iterator, e.g.
---the result of `io.lines(path)`). The key is matched exactly at the `@type{KEY,`
---entry boundary: an unanchored substring test would let `Serre1979` spuriously
---match `@book{Serre1979b,` (a different key), and an unescaped key would
---mis-match on '.'/'-'. Anchoring here keeps the append idempotent against a
---large shared bib without dropping legitimately-new, prefix-colliding keys.
---@param lines function line iterator
---@param citekey string
---@return boolean
local function citekey_present(lines, citekey)
  local pat = '^@%w+%s*{%s*' .. lua_escape(citekey) .. '%s*,'
  for line in lines do
    if line:match(pat) then
      return true
    end
  end
  return false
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
    vim.notify_once('[snacks-zotero] Could not find a bibliography file', vim.log.levels.WARN)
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

  if citekey_present(lines, citekey) then
    return
  end

  local bib_entry = bib.entry_to_bib_entry({ value = item })

  -- Optional syntactic guard: refuse to append entries that biber/biblatex
  -- would reject (raw non-ASCII, malformed year, unbalanced braces, etc.).
  if config.get().validate_bib_entry then
    local ok_v, errors = bib.validate_bib_entry(bib_entry)
    if not ok_v then
      notify(
        ('Refusing to write %s — invalid bib entry:\n  %s'):format(citekey, table.concat(errors, '\n  ')),
        vim.log.levels.ERROR)
      return
    end
  end

  local file = io.open(bib_path, 'a')
  if file == nil then
    notify('Could not open ' .. bib_path .. ' for appending', vim.log.levels.ERROR)
    return
  end
  file:write(bib_entry)
  file:close()
  notify('Wrote ' .. citekey .. ' to ' .. bib_path)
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
  local cfg = config.get()
  local creators = pre_entry.creators or {}
  local author = creators[1] or {}
  local last_name = author.lastName or 'NA'
  local raw_year = pre_entry.year or pre_entry.date or 'NA'
  local year = extract_year(raw_year)
  -- Only write the extracted year back into the entry when it's a real year.
  -- The ' ¿? ' placeholder is a display affordance — leaking it into
  -- pre_entry.year poisons the bibtex output (biber rejects non-numeric years).
  if year ~= ' ¿? ' then
    pre_entry.year = year
  else
    pre_entry.year = nil
  end

  local options = get_attachment_options(pre_entry)
  local empty_icon = ' '
  local icon_tbl = { empty_icon, empty_icon, empty_icon }
  for _, opt in ipairs(options) do
    if opt.type == 'zotero' then
      icon_tbl[1] = cfg.picker.with_icons and '' or 'Z'
    elseif opt.type == 'doi' then
      icon_tbl[2] = cfg.picker.with_icons and '󰖟' or 'D'
    elseif opt.type == 'pdf' then
      icon_tbl[3] = cfg.picker.with_icons and '󰈙' or 'P'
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
---@param opts table|nil Per-call overrides (currently: `collection`).
function M.picker(opts)
  opts = opts or {}
  local cfg = config.get()

  local ok, Snacks = pcall(require, 'snacks')
  if not ok or not Snacks.picker then
    notify('snacks.nvim is not available. Install folke/snacks.nvim.', vim.log.levels.ERROR)
    return
  end

  local ft_options = cfg.ft[vim.bo.filetype] or cfg.ft.default --[[@as Zotero.FileType]]
  local collection = opts.collection or cfg.collection

  local raw_items = get_items(collection)
  local items = {}
  for _, pre_entry in ipairs(raw_items) do
    table.insert(items, make_item(pre_entry))
  end

  if #items == 0 then
    notify('No Zotero items found.', vim.log.levels.WARN)
    return
  end

  -- Column widths mirror telescope's entry_display: icons (3), author/year (24),
  -- title (remaining).
  local function format_item(item, _picker)
    local hl = cfg.picker.hlgroups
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
  lua_escape = lua_escape,
  citekey_present = citekey_present,
}

return M
