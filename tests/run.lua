-- Runtime test harness for snacks-zotero.nvim.
-- Run with:
--   nvim --headless -u tests/minimal_init.lua -l tests/run.lua
-- Exits 0 on success, 1 on first failed assertion.

local failures = 0
local passes = 0

local function check(name, ok, msg)
  if ok then
    passes = passes + 1
    io.stdout:write('  ok  ' .. name .. '\n')
  else
    failures = failures + 1
    io.stdout:write(' FAIL ' .. name .. (msg and (' — ' .. msg) or '') .. '\n')
  end
end

local function section(title)
  io.stdout:write('\n── ' .. title .. ' ──\n')
end

-- ─── 1. Module load ────────────────────────────────────────────────────────
section('module load')

local ok_bib, bib = pcall(require, 'snacks_zotero.bib')
check('require snacks_zotero.bib', ok_bib, ok_bib and nil or tostring(bib))

local ok_db, database = pcall(require, 'snacks_zotero.database')
check('require snacks_zotero.database', ok_db, ok_db and nil or tostring(database))

local ok_init, sz = pcall(require, 'snacks_zotero')
check('require snacks_zotero', ok_init, ok_init and nil or tostring(sz))

local ok_cfg, cfg_mod = pcall(require, 'snacks_zotero.config')
check('require snacks_zotero.config', ok_cfg, ok_cfg and nil or tostring(cfg_mod))

if not (ok_bib and ok_db and ok_init and ok_cfg) then
  io.stdout:write('\nCannot continue — core modules failed to load.\n')
  vim.cmd('cquit 1')
end

-- ─── 2. plugin/snacks_zotero.lua auto-loaded ───────────────────────────────
section('plugin/* auto-load')

vim.cmd('runtime! plugin/snacks_zotero.lua')
check('vim.g.loaded_snacks_zotero set', vim.g.loaded_snacks_zotero == true)
check(':SnacksZotero registered',
  vim.fn.exists(':SnacksZotero') == 2)

-- ─── 3. Setup merges defaults ──────────────────────────────────────────────
section('setup merges user config')

sz.setup({ pdf_opener = '/usr/bin/xpdf', picker = { with_icons = false } })
local cfg = cfg_mod.get()
check('pdf_opener applied',      cfg.pdf_opener == '/usr/bin/xpdf')
check('picker.with_icons applied', cfg.picker.with_icons == false)
check('default zotero_db_path kept',
  cfg.zotero_db_path == '~/Zotero/zotero.sqlite')
check('ft.tex insert_key_formatter default kept',
  type(cfg.ft.tex.insert_key_formatter) == 'function')

-- defaults() returns a fresh deepcopy
local d1 = cfg_mod.defaults()
d1.pdf_opener = 'mutated'
local d2 = cfg_mod.defaults()
check('defaults() returns fresh copies', d2.pdf_opener == nil)

-- Reset to a clean default for subsequent tests.
sz.setup({})

-- ─── 4. Small pure helpers ─────────────────────────────────────────────────
section('internal helpers')

local internal = sz._internal

check('extract_year ISO',      internal.extract_year('2021-03-14') == '2021')
check('extract_year year-only', internal.extract_year('2021') == '2021')
check('extract_year unknown',  internal.extract_year('n.d.') == ' ¿? ')

check('pad_left short', internal.pad_left('x', 5) == '    x')
check('pad_left equal', internal.pad_left('abcde', 5) == 'abcde')
check('pad_left long',  internal.pad_left('abcdef', 5) == 'abcdef')

-- citekey_present: the append-dedup must match the key EXACTLY at the
-- `@type{KEY,` boundary (not as a substring) and treat '.'/'-' literally, so a
-- large shared bib does not swallow legitimately-new, prefix-colliding keys.
local function iter(tbl)
  local i = 0
  return function() i = i + 1; return tbl[i] end
end
check('citekey_present exact match',
      internal.citekey_present(iter({ '@book{Serre1979,', '  title = {Trees},' }), 'Serre1979') == true)
check('citekey_present ignores prefix collision',
      internal.citekey_present(iter({ '@book{Serre1979b,' }), 'Serre1979') == false)
check('citekey_present tolerates spaces',
      internal.citekey_present(iter({ '@article{ foo2020 ,' }), 'foo2020') == true)
check('citekey_present escapes magic (match)',
      internal.citekey_present(iter({ '@misc{foo.bar-2020,' }), 'foo.bar-2020') == true)
check('citekey_present escapes magic (no false match)',
      internal.citekey_present(iter({ '@misc{fooXbarY2020,' }), 'foo.bar-2020') == false)
check('citekey_present absent key',
      internal.citekey_present(iter({ '@book{Other2000,' }), 'Serre1979') == false)

-- ─── 5. bib.entry_to_bib_entry ─────────────────────────────────────────────
section('bib.entry_to_bib_entry')

local mock_item = {
  citekey = 'doe2021widgets',
  itemType = 'article',
  title = 'On Widgets',
  year = '2021',
  DOI = '10.1000/xyz',
  creators = {
    { firstName = 'Jane',  lastName = 'Doe',  creatorType = 'author' },
    { firstName = 'Bob',   lastName = 'Roe',  creatorType = 'author' },
  },
}

local bib_str = bib.entry_to_bib_entry({ value = mock_item })
check('bib has @article',             bib_str:match('^@article{') ~= nil)
check('bib has citekey',              bib_str:match('doe2021widgets') ~= nil)
check('bib has title',                bib_str:match('title = {On Widgets}') ~= nil)
check('bib has author',               bib_str:match('author = {Doe, Jane and Roe, Bob}') ~= nil)
check('bib has DOI',                  bib_str:match('DOI = {10%.1000/xyz}') ~= nil)
check('bib omits citekey field',      bib_str:match('\n%s*citekey = ') == nil)
check('bib omits itemType field',     bib_str:match('\n%s*itemType = ') == nil)
check('bib terminates with }',        bib_str:match('}\n$') ~= nil)

-- ─── 6. make_item: Snacks item shape ───────────────────────────────────────
section('make_item picker entry shape')

local make_item = internal.make_item
sz.setup({ picker = { with_icons = false } })  -- ascii icons for deterministic strings

local picker_item = make_item(vim.deepcopy(mock_item))

check('item.text is string',          type(picker_item.text) == 'string')
check('item.text contains author',    picker_item.text:match('Doe') ~= nil)
check('item.text contains year',      picker_item.text:match('2021') ~= nil)
check('item.text contains title',     picker_item.text:match('Widgets') ~= nil)
check('item.text contains citekey',   picker_item.text:match('doe2021widgets') ~= nil)
check('item.preview.text is bibtex',  type(picker_item.preview) == 'table'
                                      and picker_item.preview.ft == 'bibtex')
check('item.preview.text contains citekey',
      picker_item.preview.text:match('doe2021widgets') ~= nil)
check('item._entry preserved',        picker_item._entry.citekey == 'doe2021widgets')
check('item._author_year formatted',  picker_item._author_year == 'Doe, 2021')
check('item._title preserved',        picker_item._title == 'On Widgets')
check('item._icon is 3 chars',        #picker_item._icon >= 3)
-- with_icons=false means the PDF/DOI/Zotero slots each show a single letter or space.
check('item._icon includes Z for zotero', picker_item._icon:find('Z') ~= nil)
check('item._icon includes D for DOI',    picker_item._icon:find('D') ~= nil)

-- An item without attachment / DOI still formats safely.
-- (A 'zotero' slot is always populated since every item has a selectable key.)
local bare = make_item({ citekey = 'bare2020', title = 'Bare', creators = {} })
check('bare item has NA author',      bare._author_year == 'NA, ' .. internal.extract_year('NA'))
check('bare item icon has Z only',    bare._icon:sub(1, 1) == 'Z'
                                      and bare._icon:sub(2, 2) == ' '
                                      and bare._icon:sub(3, 3) == ' ')

-- Year-less items must NOT carry the ' ¿? ' display placeholder into the
-- entry's `year` field — that string would leak into the .bib file and
-- crash biber compilation.
local yearless_entry = { citekey = 'no2020year', title = 'X', creators = {} }
make_item(yearless_entry)
check('year placeholder not written to entry',
      yearless_entry.year == nil or yearless_entry.year:match('^%d%d%d%d') ~= nil)
local yearless_bib = bib.entry_to_bib_entry({ value = yearless_entry })
check('year-less bib entry has no spanish question mark',
      yearless_bib:find('¿', 1, true) == nil)
check('year-less bib entry has no year field at all',
      yearless_bib:match('\n%s*year%s*=') == nil)

-- ─── 6b. bib.validate_bib_entry ────────────────────────────────────────────
section('bib.validate_bib_entry')

local good = bib.entry_to_bib_entry({ value = mock_item })
local ok_v, errs = bib.validate_bib_entry(good)
check('valid entry passes', ok_v, errs and table.concat(errs, '; '))

-- non-ASCII (the original bug)
local poisoned = '@article{foo,\n  year = { ¿? },\n}\n'
local ok2, errs2 = bib.validate_bib_entry(poisoned)
check('non-ASCII year fails', not ok2)
check('non-ASCII year reports field',
      errs2 and table.concat(errs2, '; '):find('year') ~= nil)

-- malformed year
local bad_year = '@article{foo,\n  year = {n.d.},\n}\n'
local ok3 = bib.validate_bib_entry(bad_year)
check('non-numeric year fails', not ok3)

-- unbalanced braces
local unbalanced = '@article{foo,\n  title = {Hello}}},\n}\n'
local ok4 = bib.validate_bib_entry(unbalanced)
check('unbalanced braces fail', not ok4)

-- bad citekey
local bad_key = '@article{has spaces,\n  year = {2021},\n}\n'
local ok5 = bib.validate_bib_entry(bad_key)
check('citekey with spaces fails', not ok5)

-- ─── 7. database.get_items against a fabricated SQLite db ─────────────────
section('database.get_items end-to-end')

-- Fabricate a tiny zotero.sqlite in /tmp that mirrors just the tables the
-- extension queries, then verify get_items() returns a well-formed entry.
local sqlite_ok, sqlite = pcall(require, 'sqlite')
if not sqlite_ok then
  check('sqlite.lua available', false, 'skipping DB test: ' .. tostring(sqlite))
else
  check('sqlite.lua available', true)

  local db_path = '/tmp/snacks_zotero_test.sqlite'
  os.remove(db_path)

  local db = sqlite.new(db_path)
  db:open()

  db:execute([[
    CREATE TABLE items (itemID INTEGER PRIMARY KEY, key TEXT, itemTypeID INTEGER);
    CREATE TABLE itemTypes (itemTypeID INTEGER PRIMARY KEY, typeName TEXT);
    CREATE TABLE fields (fieldID INTEGER PRIMARY KEY, fieldName TEXT);
    CREATE TABLE itemDataValues (valueID INTEGER PRIMARY KEY, value TEXT);
    CREATE TABLE itemData (itemID INTEGER, fieldID INTEGER, valueID INTEGER);
    CREATE TABLE creators (creatorID INTEGER PRIMARY KEY, firstName TEXT, lastName TEXT);
    CREATE TABLE creatorTypes (creatorTypeID INTEGER PRIMARY KEY, creatorType TEXT);
    CREATE TABLE itemCreators (itemID INTEGER, creatorID INTEGER, creatorTypeID INTEGER, orderIndex INTEGER);
    CREATE TABLE itemAttachments (itemID INTEGER, parentItemID INTEGER, path TEXT, contentType TEXT, linkMode INTEGER);
    CREATE TABLE collections (collectionID INTEGER PRIMARY KEY, collectionName TEXT);
    CREATE TABLE collectionItems (collectionID INTEGER, itemID INTEGER);

    INSERT INTO items VALUES (1, 'ABC123', 1);
    INSERT INTO itemTypes VALUES (1, 'journalArticle');

    -- fields
    INSERT INTO fields VALUES (1, 'title');
    INSERT INTO fields VALUES (2, 'date');
    INSERT INTO fields VALUES (3, 'DOI');
    INSERT INTO fields VALUES (4, 'citationKey');

    INSERT INTO itemDataValues VALUES (1, 'Title of Paper');
    INSERT INTO itemDataValues VALUES (2, '2021-05-01');
    INSERT INTO itemDataValues VALUES (3, '10.1000/xyz');
    INSERT INTO itemDataValues VALUES (4, 'doe2021paper');

    INSERT INTO itemData VALUES (1, 1, 1);
    INSERT INTO itemData VALUES (1, 2, 2);
    INSERT INTO itemData VALUES (1, 3, 3);
    INSERT INTO itemData VALUES (1, 4, 4);

    INSERT INTO creators VALUES (1, 'Jane', 'Doe');
    INSERT INTO creatorTypes VALUES (1, 'author');
    INSERT INTO itemCreators VALUES (1, 1, 1, 0);
  ]])
  db:close()

  -- Point the extension at our fabricated DB; pass a bogus BBT path so the
  -- optional connection silently fails (Zotero-8 native path still works).
  database.connect({
    zotero_db_path        = db_path,
    better_bibtex_db_path = '/tmp/snacks_zotero_test__nonexistent.sqlite',
  })

  local items = database.get_items(nil)
  check('get_items returned one item', #items == 1, 'got ' .. tostring(#items))
  if #items == 1 then
    local it = items[1]
    check('item.citekey from native table', it.citekey == 'doe2021paper')
    check('item.title',                     it.title == 'Title of Paper')
    check('item.itemType',                  it.itemType == 'journalArticle')
    check('item.DOI',                       it.DOI == '10.1000/xyz')
    check('item.creators[1].lastName',      it.creators[1] and it.creators[1].lastName == 'Doe')
  end

  -- round-trip through make_item to ensure the DB output feeds the picker.
  if #items == 1 then
    local mi = make_item(items[1])
    check('DB→make_item has citekey in preview',
          mi.preview.text:match('doe2021paper') ~= nil)
  end

  os.remove(db_path)
end

-- ─── Summary ───────────────────────────────────────────────────────────────
io.stdout:write(string.format('\n%d passed, %d failed\n', passes, failures))
if failures > 0 then
  vim.cmd('cquit 1')
else
  vim.cmd('quit')
end
