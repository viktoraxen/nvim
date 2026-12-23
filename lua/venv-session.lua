--- Activates the virtual environment of the project, and deactivates it when the project is left.
--- Other environments are picked, and restored with the session, by venv.nvim.
local M = {}

---@param venv string? nil to only deactivate the current one
local function set_venv(venv)
  local old = vim.env.VIRTUAL_ENV
  local dirs = vim.split(vim.env.PATH or "", ":", { plain = true })

  if old then
    dirs = vim.tbl_filter(function(dir)
      return dir ~= old .. "/bin"
    end, dirs)
  end
  if venv then
    table.insert(dirs, 1, venv .. "/bin")
  end

  vim.env.PATH = table.concat(dirs, ":")
  vim.env.VIRTUAL_ENV = venv
end

---Activates the environment in the current directory, if there is one.
function M.activate()
  for _, name in ipairs({ ".venv", "venv", "env" }) do
    local venv = vim.fn.getcwd() .. "/" .. name
    if vim.fn.executable(venv .. "/bin/python") == 1 then
      if vim.env.VIRTUAL_ENV ~= venv then
        set_venv(venv)
      end
      return
    end
  end
end

function M.leave()
  if vim.env.VIRTUAL_ENV then
    set_venv(nil)
  end
  -- Stored in sessions by venv.nvim
  vim.g.VenvSession = nil
end

---Needed when the directory didn't change, which is otherwise what activates it.
function M.enter()
  if not vim.env.VIRTUAL_ENV then
    M.activate()
  end
end

return M
