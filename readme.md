# snacks-zotero.nvim

A [Snacks.nvim](https://github.com/folke/snacks.nvim) picker for
[Zotero](https://www.zotero.org/) citations. Snacks-native port of
[telescope-zotero.nvim](https://github.com/jmbuhr/telescope-zotero.nvim),
compatible with Zotero 7 (via Better BibTeX) and Zotero 8 (native citation
keys).

Behaviour is identical to the Telescope version — only the picker backend
changed. Configuration keys, filetype handlers, and the insert / attachment
flow carry over unchanged.

## Dependencies

| Plugin | Role |
|---|---|
| [folke/snacks.nvim](https://github.com/folke/snacks.nvim) | Picker UI |
| [kkharji/sqlite.lua](https://github.com/kkharji/sqlite.lua) | Read Zotero's SQLite databases |
| [Zotero](https://www.zotero.org/) | Must be installed locally |
| [Better BibTeX](https://retorque.re/zotero-better-bibtex/) | Required on Zotero 7; optional on Zotero 8 |

## Installation

**lazy.nvim**

```lua
{
  "Chiarandini/snacks-zotero.nvim",
  dependencies = {
    "folke/snacks.nvim",
    "kkharji/sqlite.lua",
  },
  ft = { "tex", "plaintex", "markdown", "quarto", "typst", "org", "asciidoc" },
  opts = {},
  config = function(_, opts)
    require("snacks_zotero").setup(opts)
    vim.keymap.set("n", "<localleader>z",
      "<cmd>SnacksZotero<cr>",
      { buffer = 0, desc = "Zotero citation picker" })
  end,
}
```

## Usage

```
:SnacksZotero
```

Or call it programmatically:

```lua
require("snacks_zotero").picker()
```

Inside the picker:

| Key | Action |
|---|---|
| `<CR>` | Insert the citation at the cursor (and append the entry to the project bib file if missing) |
| `<C-o>` (insert) / `o` (normal) | Open an attachment — PDF, DOI, or the item in Zotero |

The preview pane shows the full BibTeX entry, highlighted with the `bibtex`
filetype.

## Configuration

All options from `telescope-zotero.nvim` apply verbatim.

```lua
---@type Zotero.Configuration
require("snacks_zotero").setup({
  zotero_db_path        = "~/Zotero/zotero.sqlite",
  better_bibtex_db_path = "~/Zotero/better-bibtex.sqlite",
  zotero_storage_path   = "~/Zotero/storage",
  pdf_opener            = nil,       -- e.g. "sioyek" or "zathura"
  collection            = nil,       -- scope the picker to a single collection

  picker = {
    with_icons = true,               -- NerdFont icons in the left column
    hlgroups = {
      icons       = "SpecialChar",
      author_year = "Comment",
      title       = "Title",
    },
  },

  -- Filetype handlers: { insert_key_formatter, locate_bib }
  -- See the telescope-zotero README for the full default table and the
  -- list of supported filetypes (quarto, tex, plaintex, asciidoc, typst,
  -- org, default).
  ft = { ... },
})
```

### Zotero 7 vs 8

On Zotero 8, citation keys live in `zotero.sqlite` natively and the plugin
reads them directly. On Zotero 7, citation keys come from Better BibTeX's
`better-bibtex.sqlite`. The plugin queries both and prefers the Better BibTeX
value when present, so systems that still depend on BBT keep working after
upgrading.

## Running the tests

A headless test harness is included under `tests/`. It exercises module
loading, config merging, entry formatting, the BibTeX serializer, and a
round-trip through a fabricated SQLite database that mirrors the subset of
the Zotero schema the plugin queries.

```
nvim --headless -u tests/minimal_init.lua -l tests/run.lua
```

The harness expects `snacks.nvim` and `sqlite.lua` at
`~/.local/share/nvim/lazy/` — adjust `tests/minimal_init.lua` if yours live
elsewhere.

## Relationship to telescope-zotero.nvim

This plugin is part of the effort to remove Telescope as a core dependency
in [NoetherVim](https://github.com/Chiarandini/NoetherVim). The original
`telescope-zotero.nvim` remains the reference implementation; this plugin
reproduces its behaviour on `snacks.picker`. The database and bib-locator
modules are near-verbatim copies, with a minor fix to
`locate_tex_bib` (undefined-variable fallthrough) and the Zotero-8 citation
key path.
