-- Local plugin: commit changes in ~/repo/venv.nvim, then :lua vim.pack.update({ "venv.nvim" })
-- Not scheduled, so that it also restores the venv of a session loaded at startup
vim.pack.add({ "file://" .. vim.fn.expand("~/repo/venv.nvim") })

vim.opt.sessionoptions:append("globals")

vim.schedule(function()
  require("which-key").add({
    { "<leader>sv", require("venv").pick, desc = "Python venvs" },
  })
end)
