-- Local plugin, in pack/local/opt/venv.nvim
-- Not scheduled, so that it also restores the venv of a session loaded at startup
vim.cmd.packadd("venv.nvim")

vim.opt.sessionoptions:append("globals")

vim.schedule(function()
  require("which-key").add({
    { "<leader>sv", require("venv").pick, desc = "Python venvs" },
  })
end)
