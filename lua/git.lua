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

---Runs git in a `vim.async` task and returns on the main loop. Throws if git fails.
---@async
---@param dir string
---@param args string[]
---@param opts? git.Opts
---@return string stdout, integer code
function M.run(dir, args, opts)
  opts = opts or {}
  local env = vim.fn.environ()
  for _, name in ipairs(repo_variables) do
    env[name] = nil
  end

  -- Not text mode, since that would strip carriage returns from patches
  local result = vim.async.await(
    3,
    vim.system,
    vim.list_extend({ "git", "-C", dir }, args),
    { env = vim.tbl_extend("force", env, opts.env or {}), clear_env = true, stdin = opts.stdin }
  )
  vim.async.await(vim.schedule)

  -- The exit code is 0 if a signal killed git
  if result.signal ~= 0 then
    error("git was killed by signal " .. result.signal, 0)
  elseif not vim.list_contains(opts.ok_codes or { 0 }, result.code) then
    local message = vim.trim(result.stderr)
    error(message ~= "" and message or ("git failed with exit code " .. result.code), 0)
  end
  return result.stdout, result.code
end

return M
