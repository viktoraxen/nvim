vim.schedule(function()
  -- Local plugin: commit changes in ~/repo/venv.nvim, then :lua vim.pack.update({ "venv.nvim" })
  vim.pack.add({ "file://" .. vim.fn.expand("~/repo/venv.nvim") })

  vim.opt.sessionoptions:append("globals")

  require("which-key").add({
    { "<leader>sv", require("venv").pick, desc = "Python venvs" },
  })
end)
