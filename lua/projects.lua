local M = {}

local function file_buffers(modified)
  return function(buf)
    return vim.bo[buf].buflisted and vim.bo[buf].buftype == "" and (not modified or vim.bo[buf].modified)
  end
end

--- Save the current session, then switch to the project in `dir` and restore its session.
--- Opens the file picker if the project has no session yet.
---@param dir string
M.open = function(dir)
  local persistence = require("persistence")

  -- Save the current project exactly like persistence does on exit
  if persistence.active() then
    vim.api.nvim_exec_autocmds("VimLeavePre", { group = "persistence" })
  end

  -- Prompt for unsaved buffers first, so that cancelling leaves the project open
  Snacks.bufdelete({ filter = file_buffers(true) })

  if vim.iter(vim.api.nvim_list_bufs()):any(file_buffers(true)) then
    return
  end

  -- The agents belong to the old project. They keep running, and come back with its session.
  require("sidekick-session").detach_all()

  -- Close the old project's files so they don't end up in the new project's session
  vim.cmd("silent! tabonly | silent! only")
  Snacks.bufdelete({ filter = file_buffers(false) })

  vim.fn.chdir(dir)

  -- Set by Neovim when a session is loaded
  vim.v.this_session = ""
  persistence.load()

  if vim.v.this_session == "" then
    Snacks.picker.files()
  end
end

return M
