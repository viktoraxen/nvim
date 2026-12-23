vim.schedule(function()
  vim.pack.add({ "https://github.com/folke/persistence.nvim" })

  require("persistence").setup()

  vim.api.nvim_create_autocmd("User", {
    pattern = "PersistenceSavePre",
    callback = function()
      -- Persistence saves in an autocommand, where SessionWritePre is not triggered
      require("sidekick-session").before_save()

      for _, win in ipairs(vim.api.nvim_list_wins()) do
        local buf = vim.api.nvim_win_get_buf(win)
        local bt = vim.bo[buf].buftype

        -- Sidekick windows are saved by sidekick-session.lua
        if (bt == "terminal" or bt == "help" or bt == "nofile") and not vim.w[win].sidekick_session_id then
          pcall(vim.api.nvim_win_close, win, true)
        end
      end
    end,
  })

  vim.api.nvim_create_autocmd("User", {
    pattern = "PersistenceSavePost",
    callback = function()
      require("sidekick-session").after_save()
    end,
  })
end)
