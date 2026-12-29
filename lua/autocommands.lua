vim.api.nvim_create_autocmd({ "VimEnter", "SessionLoadPost", "DirChanged" }, {
  desc = "Auto-activate virtual environment",
  callback = function()
    require("venv-session").activate()
  end,
})

vim.api.nvim_create_autocmd({ "BufWritePre" }, {
  desc = "Remove trailing whitespace on save",
  pattern = { "*" },
  callback = function()
    local save_cursor = vim.fn.getpos(".")
    vim.cmd([[%s/\s\+$//e]])
    vim.fn.setpos(".", save_cursor)
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = {
    "html",
    "javascript",
    "javascriptreact",
    "typescript",
    "typescriptreact",
    "css",
    "json",
    "lua",
  },
  callback = function()
    vim.bo.shiftwidth = 2
    vim.bo.tabstop = 2
  end,
  desc = "2 space indentation for certain filetypes",
})

vim.api.nvim_create_autocmd("BufReadPost", {
  desc = "Return to last cursor position when opening new file",
  callback = function(args)
    local mark = vim.api.nvim_buf_get_mark(args.buf, '"')
    local line_count = vim.api.nvim_buf_line_count(args.buf)

    if mark[1] > 0 and mark[1] <= line_count then
      vim.api.nvim_win_set_cursor(0, mark)

      vim.schedule(function()
        if vim.api.nvim_get_mode().mode ~= "t" then
          vim.cmd("normal! zz")
        end
      end)
    end
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  desc = "Open help in vertical split",
  pattern = "help",
  command = "wincmd L",
})

vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
  desc = "Wrap markdown files without breaking words",
  callback = function(args)
    if vim.bo[args.buf].filetype ~= "markdown" or vim.bo[args.buf].buftype ~= "" then
      return
    end

    for _, win in ipairs(vim.fn.win_findbuf(args.buf)) do
      if not vim.wo[win].diff then
        vim.wo[win][0].wrap = true
        vim.wo[win][0].linebreak = true
      end
    end
  end,
})

vim.api.nvim_create_autocmd("LspAttach", {
  desc = "Prefer LSP folding when the server supports it",
  callback = function(args)
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    if not client or not client:supports_method("textDocument/foldingRange") then
      return
    end

    for _, win in ipairs(vim.fn.win_findbuf(args.buf)) do
      vim.wo[win][0].foldexpr = vim.lsp.foldexpr
    end
  end,
})

vim.api.nvim_create_autocmd("VimResized", {
  desc = "Resize splits when windows resizes",
  command = "wincmd =",
})

vim.api.nvim_create_autocmd("BufRead", {
  desc = "Syntax highlighting for dotenv-files",
  pattern = { ".env", ".env.*" },
  callback = function()
    vim.bo.filetype = "dosini"
  end,
})

local cmdline_timer

vim.api.nvim_create_autocmd("CursorHold", {
  desc = "Clear commandline after a delay.",
  callback = function()
    if cmdline_timer then
      vim.fn.timer_stop(cmdline_timer)
    end

    cmdline_timer = vim.fn.timer_start(1000, function()
      vim.schedule(function()
        if vim.api.nvim_get_mode().mode == "n" then
          vim.cmd("echo ''")
        end
      end)
    end)
  end,
})

vim.api.nvim_create_autocmd({ "ColorScheme", "UIEnter" }, {
  desc = "Sync terminal background color to colorscheme",
  callback = function()
    local bg = require("highlight-utils").bg("Normal")()

    if bg then
      io.write(string.format("\027]11;#%06x\027\\", bg))
    end
  end,
})

vim.api.nvim_create_autocmd("UILeave", {
  desc = "Reset terminal background color.",
  callback = function()
    io.write("\027]111\027\\")
  end,
})

vim.api.nvim_create_autocmd("UIEnter", {
  once = true,
  desc = "Store init finished time",
  callback = function()
    vim.g._init_finished_time = vim.uv.hrtime()
  end,
})

vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    require("highlight-utils").apply()
  end,
  desc = "Set and link highlight groups on colorscheme change",
})

vim.api.nvim_create_autocmd("UIEnter", {
  desc = "Launch Neovide configuration",
  pattern = "*",
  callback = function()
    if vim.g.neovide then
      require("neovide")
    end
  end,
})
