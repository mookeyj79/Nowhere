-- Nowhere's Neovim fallback, filled from the theme's terminal colors.
vim.cmd('highlight clear')
if vim.fn.exists('syntax_on') == 1 then vim.cmd('syntax reset') end
vim.g.colors_name = 'nowhere'

local c = {
  bg = '{{bg}}', fg = '{{fg}}',
  '{{c0}}', '{{c1}}', '{{c2}}', '{{c3}}', '{{c4}}', '{{c5}}', '{{c6}}', '{{c7}}',
  '{{c8}}', '{{c9}}', '{{c10}}', '{{c11}}', '{{c12}}', '{{c13}}', '{{c14}}', '{{c15}}',
}
for i = 1, 16 do vim.g['terminal_color_' .. (i - 1)] = c[i] end

local function hl(group, spec) vim.api.nvim_set_hl(0, group, spec) end
hl('Normal', { fg = c.fg, bg = c.bg })
hl('NormalFloat', { fg = c.fg, bg = c[1] })
hl('Comment', { fg = c[9], italic = true })
hl('String', { fg = c[3] })
hl('Constant', { fg = c[10] })
hl('Number', { fg = c[10] })
hl('Identifier', { fg = c[7] })
hl('Function', { fg = c[5] })
hl('Statement', { fg = c[6] })
hl('Keyword', { fg = c[6] })
hl('Operator', { fg = c[15] })
hl('Type', { fg = c[4] })
hl('PreProc', { fg = c[6] })
hl('Special', { fg = c[7] })
hl('Error', { fg = c[2], bold = true })
hl('ErrorMsg', { fg = c[2], bold = true })
hl('WarningMsg', { fg = c[4] })
hl('Todo', { fg = c.bg, bg = c[4], bold = true })
hl('LineNr', { fg = c[9] })
hl('CursorLineNr', { fg = c[4], bold = true })
hl('CursorLine', { bg = c[1] })
hl('Visual', { bg = c[9] })
hl('Search', { fg = c.bg, bg = c[4] })
hl('IncSearch', { fg = c.bg, bg = c[5] })
hl('MatchParen', { fg = c[5], bold = true })
hl('Pmenu', { fg = c.fg, bg = c[1] })
hl('PmenuSel', { fg = c.bg, bg = c[5] })
hl('StatusLine', { fg = c.fg, bg = c[1] })
hl('StatusLineNC', { fg = c[9], bg = c[1] })
hl('VertSplit', { fg = c[9] })
hl('WinSeparator', { fg = c[9] })
hl('NonText', { fg = c[9] })
hl('DiffAdd', { fg = c[3] })
hl('DiffChange', { fg = c[4] })
hl('DiffDelete', { fg = c[2] })
hl('DiagnosticError', { fg = c[2] })
hl('DiagnosticWarn', { fg = c[4] })
hl('DiagnosticInfo', { fg = c[5] })
hl('DiagnosticHint', { fg = c[7] })
