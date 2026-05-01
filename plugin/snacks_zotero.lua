-- snacks-zotero.nvim — auto-loaded entry point.
-- Registers the user command and <Plug> mapping. Defers all real work into
-- require()s inside callbacks so the implementation modules stay cold until
-- the user actually invokes the picker.

if vim.g.loaded_snacks_zotero then return end
vim.g.loaded_snacks_zotero = true

vim.api.nvim_create_user_command('SnacksZotero', function()
  require('snacks_zotero').picker()
end, { desc = 'Open Zotero citation picker (snacks)' })

vim.keymap.set('n', '<Plug>(snacks-zotero-picker)', function()
  require('snacks_zotero').picker()
end, { desc = 'snacks-zotero: open citation picker' })
