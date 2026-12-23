local M = {}

-- Git sets these for programs it starts, like nvim as the commit message editor. They would make
-- our calls use that repo, whatever directory we pass. From `git rev-parse --local-env-vars`.
local repo_variables = {
  "GIT_ALTERNATE_OBJECT_DIRECTORIES",
  "GIT_COMMON_DIR",
  "GIT_CONFIG",
  "GIT_CONFIG_COUNT",
  "GIT_CONFIG_PARAMETERS",
  "GIT_DIR",
  "GIT_GRAFT_FILE",
  "GIT_IMPLICIT_WORK_TREE",
  "GIT_INDEX_FILE",
  "GIT_INTERNAL_SUPER_PREFIX",
  "GIT_NO_REPLACE_OBJECTS",
  "GIT_OBJECT_DIRECTORY",
  "GIT_PREFIX",
  "GIT_REPLACE_REF_BASE",
  "GIT_SHALLOW_FILE",
  "GIT_WORK_TREE",
}

---@class git.Opts
---@field env? table<string, string>
---@field stdin? string
---@field ok_codes? integer[] Exit codes that aren't errors, only 0 by default

local function start(dir, args, opts, on_exit)
  local env = vim.fn.environ()
  for _, name in ipairs(repo_variables) do
    env[name] = nil
  end
  -- Not text mode, since that would strip carriage returns from patches
  return vim.system(
    vim.list_extend({ "git", "-C", dir }, args),
    { env = vim.tbl_extend("force", env, opts.env or {}), clear_env = true, stdin = opts.stdin },
    on_exit
  )
end

local function output(result, opts)
  if not vim.list_contains(opts.ok_codes or { 0 }, result.code) then
    local message = vim.trim(result.stderr)
    error(message ~= "" and message or ("git failed with exit code " .. result.code), 0)
  end
  return result.stdout, result.code
end

---Runs git and waits for it. Throws if git fails.
---@param opts? git.Opts
---@return string stdout, integer code
function M.run(dir, args, opts)
  opts = opts or {}
  return output(start(dir, args, opts):wait(), opts)
end

---Like run, but without blocking nvim. Must be called in M.async.
---@param opts? git.Opts
---@return string stdout, integer code
function M.await(dir, args, opts)
  opts = opts or {}
  local co = coroutine.running()
  start(
    dir,
    args,
    opts,
    vim.schedule_wrap(function(result)
      coroutine.resume(co, result)
    end)
  )
  return output(coroutine.yield(), opts)
end

---Runs `fn` in a coroutine and calls back with what it returns or throws.
---@generic T
---@param fn fun(): T
---@param callback fun(result?: T, err?: string)
function M.async(fn, callback)
  coroutine.wrap(function()
    local ok, result = pcall(fn)
    -- Outside of the coroutine, which would hide errors in the callback
    vim.schedule(function()
      if ok then
        callback(result)
      else
        callback(nil, result)
      end
    end)
  end)()
end

return M
