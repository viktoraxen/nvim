-- Find Python virtual environments below the working directory, pick one with
-- snacks.nvim and activate it for the running Neovim.
local M = {}

---@class venv.Config
local defaults = {
  -- how many directories below the working directory to look for venvs
  max_depth = 5,
  -- directory names that are not searched
  exclude = { ".git", "node_modules", "site-packages", "__pycache__" },
  -- language servers that take the interpreter from `python.pythonPath`
  lsp = { "pyright", "basedpyright" },
}

---@type venv.Config
M.config = vim.deepcopy(defaults)

---@param opts? venv.Config|{}
function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
end

---@return string[]
local function find_args()
  -- pyvenv.cfg is one level below the venv
  local args = { ".", "-maxdepth", tostring(M.config.max_depth + 1), "-type", "d", "(" }

  for i, name in ipairs(M.config.exclude) do
    if i > 1 then
      table.insert(args, "-o")
    end
    vim.list_extend(args, { "-name", name })
  end
  if #M.config.exclude == 0 then
    table.insert(args, "-false")
  end

  return vim.list_extend(args, { ")", "-prune", "-o", "-name", "pyvenv.cfg", "-print" })
end

---Python version according to pyvenv.cfg. The key depends on the tool that created the venv.
---@param cfg string
---@return string?
local function python_version(cfg)
  if vim.fn.filereadable(cfg) == 0 then
    return
  end

  for _, line in ipairs(vim.fn.readfile(cfg)) do
    local version = line:match("^version%s*=%s*([%d.]+)") or line:match("^version_info%s*=%s*([%d.]+)")
    if version then
      return version
    end
  end
end

-- The venv activated by this plugin
local activated ---@type string?

---Point a running language server at the activated venv.
---@param client vim.lsp.Client
function M.update_client(client)
  -- VIRTUAL_ENV differs if something else has activated a venv since
  if not activated or activated ~= vim.env.VIRTUAL_ENV or not vim.list_contains(M.config.lsp, client.name) then
    return
  end

  local python = activated .. "/bin/python"
  if vim.tbl_get(client.settings or {}, "python", "pythonPath") == python then
    return
  end

  client.settings = vim.tbl_deep_extend("force", client.settings or {}, { python = { pythonPath = python } })
  client:notify("workspace/didChangeConfiguration", { settings = client.settings })
end

---The last activated venv, and the working directory it was activated in.
---@return { cwd: string, venv: string }?
local function read_saved()
  local ok, saved = pcall(vim.json.decode, vim.g.VenvSession or "")
  if ok and type(saved) == "table" and type(saved.cwd) == "string" and type(saved.venv) == "string" then
    return saved
  end
end

---Whether the active venv was picked for the project that the working directory is in.
---@return boolean
function M.is_picked()
  local saved = read_saved()
  local cwd = vim.fn.getcwd() -- empty if the directory was deleted
  return saved ~= nil and saved.venv == vim.env.VIRTUAL_ENV and cwd ~= "" and vim.fs.relpath(saved.cwd, cwd) ~= nil
end

---Activate the venv saved in the session that was just loaded, if it belongs to this directory.
function M.restore()
  local saved = read_saved()

  -- The global outlives the session it came from, so it can be another project's
  if not saved or saved.cwd ~= vim.fn.getcwd() then
    return
  end
  -- The venv may have been removed since
  if vim.fn.executable(saved.venv .. "/bin/python") == 1 then
    M.activate(saved.venv, { silent = true })
  end
end

---PATH without the directories of the active venv and `bin`.
---@param bin? string
---@return string[]
local function path_without(bin)
  local old = vim.env.VIRTUAL_ENV
  return vim.tbl_filter(function(dir)
    return dir ~= bin and not (old and dir == old .. "/bin")
  end, vim.split(vim.env.PATH or "", ":", { plain = true }))
end

---Deactivate the active venv, whatever activated it, and forget the picked one.
function M.deactivate()
  if vim.env.VIRTUAL_ENV then
    vim.env.PATH = table.concat(path_without(), ":")
    vim.env.VIRTUAL_ENV = nil
  end
  activated = nil
  vim.g.VenvSession = nil
  vim.cmd.redrawstatus({ bang = true })
end

---Activate the venv in `path` for this Neovim and everything started from it.
---With `save = false` it isn't stored in sessions.
---@param path string
---@param opts? { silent?: boolean, save?: boolean }
---@return boolean activated
function M.activate(path, opts)
  opts = opts or {}
  path = vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))

  local bin = path .. "/bin"
  local python = bin .. "/python"

  if vim.fn.executable(python) ~= 1 then
    vim.notify("No Python interpreter in " .. path, vim.log.levels.ERROR, { title = "venv" })
    return false
  end

  local dirs = path_without(bin)
  table.insert(dirs, 1, bin)

  vim.env.PATH = table.concat(dirs, ":")
  vim.env.VIRTUAL_ENV = path
  -- Overrides the venv's standard library, so activate scripts unset it too
  vim.env.PYTHONHOME = nil

  activated = path
  if opts.save ~= false then
    -- Stored by :mksession if 'sessionoptions' contains "globals"
    vim.g.VenvSession = vim.json.encode({ cwd = vim.fn.getcwd(), venv = path })
  end

  vim.iter(vim.lsp.get_clients()):each(M.update_client)
  vim.cmd.redrawstatus({ bang = true })

  if not opts.silent then
    vim.notify("Activated " .. vim.fn.fnamemodify(path, ":~:."), vim.log.levels.INFO, { title = "venv" })
  end

  return true
end

---@class venv.Item: snacks.picker.finder.Item
---@field path string
---@field version? string
---@field active boolean

---The venvs below `cwd`.
---@async
---@param cwd string
---@return venv.Item[]
local function find(cwd)
  -- Not vim.fs.dir, which would block while it searches
  local cmd = vim.list_extend({ "find" }, find_args())
  -- The exit code is ignored: find fails if any directory is unreadable, the results are still good
  local result = vim.async.await(3, vim.system, cmd, { cwd = cwd, text = true })
  vim.async.await(vim.schedule)

  local active = vim.env.VIRTUAL_ENV
  return vim
    .iter(vim.split(result.stdout, "\n", { plain = true, trimempty = true }))
    :map(function(line)
      local dir = line:match("^%./(.+)/pyvenv%.cfg$")
      -- "./pyvenv.cfg": the working directory is itself a venv
      local path = dir and vim.fs.joinpath(cwd, dir) or cwd
      return {
        text = dir or ".",
        path = path,
        version = python_version(vim.fs.joinpath(path, "pyvenv.cfg")),
        active = path == active,
      }
    end)
    :totable()
end

---@param items venv.Item[]
local function open_picker(items)
  Snacks.picker.pick({
    source = "venv",
    title = "Python venvs",
    layout = "select",
    items = items,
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

local search ---@type vim.async.Task? the running search

---Pick a venv below the working directory and activate it.
function M.pick()
  -- A second press while find is still running must not open two pickers
  if search and not search:completed() then
    return
  end
  local cwd = vim.fs.normalize(vim.fn.getcwd())
  search = vim.async
    .run(function()
      open_picker(find(cwd))
    end)
    :raise_on_error()
end

return M
