-- Find Python virtual environments below the working directory, pick one with
-- snacks.nvim and activate it for the running Neovim.
local M = {}

---@class venv.Config
M.config = {
  -- how many directories below the working directory to look for venvs
  max_depth = 5,
  -- directory names that are not searched
  exclude = { ".git", "node_modules", "site-packages", "__pycache__" },
  -- language servers that take the interpreter from `python.pythonPath`
  lsp = { "pyright", "basedpyright" },
}

---@param opts? venv.Config|{}
function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
end

---@return string[]
local function find_args()
  -- pyvenv.cfg is one level below the venv
  local args = { ".", "-maxdepth", tostring(M.config.max_depth + 1), "-type", "d", "(" }

  for i, name in ipairs(M.config.exclude) do
    if i > 1 then
      args[#args + 1] = "-o"
    end
    vim.list_extend(args, { "-name", name })
  end
  if #M.config.exclude == 0 then
    args[#args + 1] = "-false"
  end

  return vim.list_extend(args, { ")", "-prune", "-o", "-name", "pyvenv.cfg", "-print" })
end

--- Python version according to pyvenv.cfg. The key depends on the tool that created the venv.
---@param cfg string
---@return string?
local function python_version(cfg)
  local file = io.open(cfg, "r")
  if not file then
    return
  end

  local version
  for line in file:lines() do
    version = version or line:match("^version%s*=%s*([%d.]+)") or line:match("^version_info%s*=%s*([%d.]+)")
  end
  file:close()

  return version
end

-- The venv activated by this plugin
local activated ---@type string?

--- Point a running language server at the activated venv.
---@param client vim.lsp.Client
function M.update_client(client)
  -- VIRTUAL_ENV differs if something else has activated a venv since
  if not activated or activated ~= vim.env.VIRTUAL_ENV or not vim.tbl_contains(M.config.lsp, client.name) then
    return
  end

  local python = activated .. "/bin/python"
  if vim.tbl_get(client.settings or {}, "python", "pythonPath") == python then
    return
  end

  client.settings = vim.tbl_deep_extend("force", client.settings or {}, { python = { pythonPath = python } })
  client:notify("workspace/didChangeConfiguration", { settings = client.settings })
end

--- Activate the venv saved in the session that was just loaded, if it belongs to this directory.
function M.restore()
  local ok, saved = pcall(vim.json.decode, vim.g.VenvSession or "")

  -- The global outlives the session it came from, so it can be another project's
  if not ok or type(saved) ~= "table" or saved.cwd ~= vim.fn.getcwd() or type(saved.venv) ~= "string" then
    return
  end
  -- The venv may have been removed since
  if vim.fn.executable(saved.venv .. "/bin/python") == 1 then
    M.activate(saved.venv, { silent = true })
  end
end

--- Activate the venv in `path` for this Neovim and everything started from it.
---@param path string
---@param opts? { silent?: boolean }
---@return boolean activated
function M.activate(path, opts)
  path = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))

  local bin = path .. "/bin"
  local python = bin .. "/python"

  if vim.fn.executable(python) ~= 1 then
    vim.notify("No Python interpreter in " .. path, vim.log.levels.ERROR, { title = "venv" })
    return false
  end

  local old = vim.env.VIRTUAL_ENV
  local dirs = vim.tbl_filter(function(dir)
    return dir ~= bin and not (old and dir == old .. "/bin")
  end, vim.split(vim.env.PATH or "", ":", { plain = true }))
  table.insert(dirs, 1, bin)

  vim.env.PATH = table.concat(dirs, ":")
  vim.env.VIRTUAL_ENV = path
  -- Overrides the venv's standard library, so activate scripts unset it too
  vim.env.PYTHONHOME = nil

  activated = path
  -- Stored by :mksession if 'sessionoptions' contains "globals"
  vim.g.VenvSession = vim.json.encode({ cwd = vim.fn.getcwd(), venv = path })

  vim.iter(vim.lsp.get_clients()):each(M.update_client)
  vim.cmd.redrawstatus({ bang = true })

  if not (opts and opts.silent) then
    vim.notify("Activated " .. vim.fn.fnamemodify(path, ":~:."), vim.log.levels.INFO, { title = "venv" })
  end

  return true
end

--- Pick a venv below the working directory and activate it.
function M.pick()
  local cwd = vim.fs.normalize(vim.fn.getcwd())
  local active = vim.env.VIRTUAL_ENV

  Snacks.picker.pick({
    source = "venv",
    title = "Python venvs",
    layout = "select",
    finder = function(_, ctx)
      return require("snacks.picker.source.proc").proc({
        cmd = "find",
        args = find_args(),
        cwd = cwd,
        -- find fails if any directory is unreadable, the results are still good
        notify = false,
        transform = function(item)
          local dir = item.text:match("^%./(.+)/pyvenv%.cfg$")
          -- "./pyvenv.cfg": the working directory is itself a venv
          item.path = dir and (cwd .. "/" .. dir) or cwd
          item.text = dir or "."
          item.version = python_version(item.path .. "/pyvenv.cfg")
          item.active = item.path == active
        end,
      }, ctx)
    end,
    format = function(item)
      return {
        { item.active and "● " or "  ", "DiagnosticOk" },
        { item.text },
        { item.version and "  " .. item.version or "", "Comment" },
      }
    end,
    confirm = function(picker, item)
      picker:close()
      if item then
        M.activate(item.path)
      end
    end,
  })
end

return M
