# snacks-zotero.nvim

A [snacks.nvim](https://github.com/folke/snacks.nvim) picker for
[Zotero](https://www.zotero.org/) citations. Snacks-native port of
[telescope-zotero.nvim](https://github.com/jmbuhr/telescope-zotero.nvim),
compatible with Zotero 7 (via Better BibTeX) and Zotero 8 (native citation
keys).

In-editor reference: `:h snacks-zotero`.

## Requirements

- Neovim >= 0.10
- [folke/snacks.nvim](https://github.com/folke/snacks.nvim) with `picker` enabled
- [kkharji/sqlite.lua](https://github.com/kkharji/sqlite.lua)
- Zotero installed locally
- [Better BibTeX](https://retorque.re/zotero-better-bibtex/) — required on Zotero 7, optional on Zotero 8

## Install

```lua
{
  "Chiarandini/snacks-zotero.nvim",
  dependencies = { "folke/snacks.nvim", "kkharji/sqlite.lua" },
  ft   = { "tex", "plaintex", "markdown", "quarto",
           "typst", "org", "asciidoc" },
  opts = {},
  keys = {
    { "<localleader>z", "<Plug>(snacks-zotero-picker)",
      desc = "Zotero citation picker", ft = "tex" },
  },
}
```

Calling `setup()` is optional — the plugin auto-loads `:SnacksZotero` and
`<Plug>(snacks-zotero-picker)` from `plugin/snacks_zotero.lua`. `setup()`
exists only to override defaults (paths, picker UI, filetype handlers).

## Health

```vim
:checkhealth snacks_zotero
```

Verifies Neovim version, snacks.picker availability, sqlite.lua, and the
configured Zotero / Better BibTeX / storage paths.

## Configuration & full reference

See `:h snacks-zotero-config`. The schema mirrors `telescope-zotero.nvim`
verbatim, plus one extra option:

- `validate_bib_entry` (default `false`) — when `true`, run a syntactic
  check on each generated bib entry before appending it. Refuses entries
  with non-ASCII placeholders (e.g. ` ¿? ` from a missing year), malformed
  years (`n.d.`, `forthcoming`), unbalanced braces, or invalid citekeys.

## Tests

```sh
nvim --headless -u tests/minimal_init.lua -l tests/run.lua
```

Expects `snacks.nvim` and `sqlite.lua` under `~/.local/share/nvim/lazy/`.

## License

MIT. Ported from telescope-zotero.nvim, copyright Jannik Buhr, also MIT.
