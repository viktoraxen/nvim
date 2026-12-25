local M = {}

local TITLE = "PR review"

---@param msg string
function M.error(msg)
  Snacks.notify.error(msg, { title = TITLE })
end

---@param msg string
function M.warn(msg)
  Snacks.notify.warn(msg, { title = TITLE })
end

---@param msg string
function M.info(msg)
  Snacks.notify.info(msg, { title = TITLE })
end

--- Run git asynchronously; `cb` gets trimmed stdout on success, on the main loop.
--- Failures are reported and `cb` is not called.
---@param args string[]
---@param cwd string
---@param cb fun(out: string)
function M.git(args, cwd, cb)
  vim.system(vim.list_extend({ "git" }, args), { cwd = cwd, text = true }, function(res)
    vim.schedule(function()
      if res.code ~= 0 then
        M.error(("`git %s` failed:\n%s"):format(table.concat(args, " "), vim.trim(res.stderr or "")))
        return
      end
      cb(vim.trim(res.stdout or ""))
    end)
  end)
end

---@return boolean
function M.in_visual()
  return vim.fn.mode():find("^[vV\22]") ~= nil
end

return M
