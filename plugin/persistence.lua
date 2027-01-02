-- Not scheduled, since `:restart` can load a session before that
require("projects").setup()

vim.schedule(function()
  vim.pack.add({ "https://github.com/folke/persistence.nvim" })

  require("persistence").setup()
  require("projects").save_on_exit()
end)
