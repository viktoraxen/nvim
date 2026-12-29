---Activates the virtual environment of the project, and deactivates it when the project is left.
---Other environments are picked, and restored with the session, by venv.nvim.
local M = {}

---Activates the environment in the current directory, if there is one and no other was picked.
function M.activate()
  local venv = require("venv")
  if venv.is_picked() then
    return
  end
  for _, name in ipairs({ ".venv", "venv", "env" }) do
    local path = vim.fs.joinpath(vim.fn.getcwd(), name)
    if vim.fn.executable(path .. "/bin/python") == 1 then
      if vim.env.VIRTUAL_ENV ~= path then
        -- Not saved, since that would replace the picked one before the session has restored it
        venv.activate(path, { silent = true, save = false })
      end
      return
    end
  end
end

function M.leave()
  require("venv").deactivate()
end

---Needed when the directory didn't change, which is otherwise what activates it.
function M.enter()
  if not vim.env.VIRTUAL_ENV then
    M.activate()
  end
end

return M
