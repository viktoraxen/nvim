local M = {}

local TITLE = "PR review"

---@param msg string
function M.error(msg)
  vim.notify(msg, vim.log.levels.ERROR, { title = TITLE })
end

---@param msg string
function M.warn(msg)
  vim.notify(msg, vim.log.levels.WARN, { title = TITLE })
end

---@param msg string
function M.info(msg)
  vim.notify(msg, vim.log.levels.INFO, { title = TITLE })
end

---Run an async function in a task of its own. An error ends it and is shown
---to the user, so async functions raise their failures with `error(msg, 0)`.
---@param fn async fun(...)
---@param ... any arguments for `fn`
function M.run(fn, ...)
  -- detached: started from inside another task, it must not fail or close that one
  vim.async.run(fn, ...):detach():on_complete(vim.schedule_wrap(function(err)
    if err then
      M.error(tostring(err))
    end
  end))
end

---Call an async function, putting `msg` before the error it raises.
---@async
---@generic T
---@param msg string
---@param fn async fun(...): T
---@param ... any arguments for `fn`
---@return T
function M.wrap_error(msg, fn, ...)
  local ok, res = pcall(fn, ...)
  if not ok then
    error(msg .. "\n" .. tostring(res), 0)
  end
  return res
end

---Run a command and return its stdout, on the main loop. Raises an error when it fails.
---@async
---@param cmd string[]
---@param opts? vim.SystemOpts
---@return string
function M.system(cmd, opts)
  opts = vim.tbl_extend("force", { text = true }, opts or {})
  local res = vim.async.await(3, vim.system, cmd, opts)
  vim.async.await(vim.schedule)
  -- The exit code is 0 if a signal killed the command
  if res.signal ~= 0 then
    error(("%s was killed by signal %d"):format(cmd[1], res.signal), 0)
  elseif res.code ~= 0 then
    local msg = vim.trim(res.stderr or "")
    error(msg ~= "" and msg or ("%s failed with exit code %d"):format(cmd[1], res.code), 0)
  end
  return res.stdout or ""
end

---Run git and return its trimmed stdout.
---@async
---@param args string[]
---@param cwd string
---@return string
function M.git(args, cwd)
  local msg = ("`git %s` failed:"):format(table.concat(args, " "))
  return vim.trim(M.wrap_error(msg, M.system, vim.list_extend({ "git" }, args), { cwd = cwd }))
end

---@return boolean
function M.in_visual()
  return vim.fn.mode():find("^[vV\22]") ~= nil
end

return M
