vim.g.mapleader = " "
vim.g.maplocalleader = " "
vim.g.have_nerd_font = true

vim.opt.swapfile = false
vim.opt.completeopt = ""
vim.o.autocomplete = false

-- Global statusline
vim.opt.laststatus = 3

vim.opt.number = true
vim.opt.showcmd = false

vim.opt.showmode = false

-- Enable break indent
vim.opt.breakindent = true
vim.opt.smartindent = true

-- Case-insensitive searching UNLESS \C or one or more capital letters in the search term
vim.opt.ignorecase = true
vim.opt.smartcase = true

vim.opt.signcolumn = "auto"

vim.opt.updatetime = 250
-- Displays which-key popup later
vim.opt.timeoutlen = 1000

vim.opt.splitright = true
vim.opt.splitbelow = true

vim.opt.list = true
vim.opt.listchars = { tab = "󰄾 ", trail = "·", nbsp = "␣" }
vim.opt.fillchars = { eob = " ", msgsep = "─" }

-- Live substitutions preview
vim.opt.inccommand = "split"

-- Highlight current line number
vim.opt.cursorlineopt = "number"
vim.opt.cursorline = true

vim.opt.scrolloff = 7

vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 4
vim.opt.tabstop = 4
vim.opt.wrap = false

-- Fold by syntax, with everything open when a file is opened
vim.o.foldmethod = "expr"
vim.o.foldexpr = vim.treesitter.foldexpr
vim.o.foldlevelstart = 99
-- Show the first line, with its highlighting, for a closed fold
vim.o.foldtext = ""
-- Restoring a session would otherwise bring back the fold options it was saved with
vim.opt.sessionoptions:remove("folds")

vim.opt.winblend = 0
vim.opt.winborder = "solid"
vim.opt.pumblend = 0
vim.opt.pumheight = 7

-- Mouse back/forward buttons navigate the jumplist
vim.keymap.set("n", "<X1Mouse>", "<C-o>", { desc = "Jump back" })
vim.keymap.set("n", "<X2Mouse>", "<C-i>", { desc = "Jump forward" })
vim.keymap.set("n", "<C-LeftMouse>", "<LeftMouse><cmd>Picker lsp_definitions<cr>", { desc = "Goto definition" })
