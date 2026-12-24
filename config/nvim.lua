-- Nowhere's nvim defaults. ~/.config/nvim/init.lua (%LOCALAPPDATA%\nvim on
-- Windows) is a short file that runs this file from the clone; add your own
-- settings to that file after the dofile line.

vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

local o = vim.opt
o.number = true
o.relativenumber = true
o.mouse = 'a'
o.ignorecase = true
o.smartcase = true
o.undofile = true
o.expandtab = true
o.shiftwidth = 4
o.tabstop = 4
o.smartindent = true
o.breakindent = true
o.scrolloff = 8
o.signcolumn = 'yes'
o.cursorline = true
o.splitright = true
o.splitbelow = true
o.inccommand = 'split'
o.updatetime = 250
o.list = true
o.listchars = { tab = '» ', trail = '·', nbsp = '␣' }
-- After startup, so a machine with no clipboard tool doesn't slow it.
vim.schedule(function() o.clipboard = 'unnamedplus' end)

-- Esc clears the search highlight; yanked text flashes.
vim.keymap.set('n', '<Esc>', '<cmd>nohlsearch<CR>')
vim.api.nvim_create_autocmd('TextYankPost', {
  group = vim.api.nvim_create_augroup('nowhere-yank', { clear = true }),
  callback = function() (vim.hl or vim.highlight).on_yank() end,
})
