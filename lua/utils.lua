local M = {}

M.search_word_under_cursor = function()
  local word = "\\<" .. vim.fn.escape(vim.fn.expand("<cword>"), "\\") .. "\\>"
  if vim.fn.getreg("/") == word then
    vim.cmd("normal! n")
  else
    local pos = vim.api.nvim_win_get_cursor(0)
    vim.fn.setreg("/", word)
    vim.opt.hlsearch = true
    vim.api.nvim_win_set_cursor(0, pos)
  end
end

M.restart_neovim = function()
  local session = vim.fn.stdpath("state") .. "/restart_session.vim"
  vim.cmd("mksession! " .. vim.fn.fnameescape(session))
  -- Without the bang, Neovim also restores a session of its own, in which the agents are blank
  vim.cmd("restart! source " .. vim.fn.fnameescape(session))
end

M.get_startup_time = function()
  local finish = vim.g._init_finished_time or vim.uv.hrtime()
  return math.floor((finish - vim.g._init_started_time) / 1e6 + 0.5)
end

M.centered_input = function(prompt, cb)
  local width = 60

  Snacks.input({
    prompt = prompt,
    win = {
      relative = "editor",
      width = width,
      row = math.floor((vim.o.lines - 3) / 2),
      col = math.floor((vim.o.columns - width - 2) / 2),
    },
  }, cb)
end

return M
