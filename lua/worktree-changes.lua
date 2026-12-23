local M = {}

---@class worktree.Changes
---@field patch string What applying would change in the target, empty if nothing
---@field conflicts string[] Files that both sides changed in different ways

---Runs git without blocking nvim. Must be called in a coroutine, throws if git fails.
---Doesn't use text mode, since that would strip carriage returns from patches.
---@param opts? { env?: table<string, string>, ok_codes?: integer[] }
local function git(dir, args, opts)
  opts = opts or {}
  local co = coroutine.running()
  vim.system(
    vim.list_extend({ "git", "-C", dir }, args),
    { env = opts.env },
    vim.schedule_wrap(function(result)
      coroutine.resume(co, result)
    end)
  )
  local result = coroutine.yield()
  if not vim.list_contains(opts.ok_codes or { 0 }, result.code) then
    error(vim.trim(result.stderr), 0)
  end
  return result.stdout, result.code
end

---Commits everything in the checkout, uncommitted and untracked files included, without touching
---its index, files or branch. The commit isn't referenced by anything, so git cleans it up later.
local function snapshot(dir)
  local index = vim.trim((git(dir, { "rev-parse", "--path-format=absolute", "--git-path", "index" })))
  local temp_index = vim.fn.tempname()
  -- Starting from the real index lets git skip unchanged files
  vim.uv.fs_copyfile(index, temp_index)

  local env = {
    GIT_INDEX_FILE = temp_index,
    GIT_AUTHOR_NAME = "nvim",
    GIT_AUTHOR_EMAIL = "nvim@localhost",
    GIT_COMMITTER_NAME = "nvim",
    GIT_COMMITTER_EMAIL = "nvim@localhost",
  }
  local ok, result = pcall(function()
    git(dir, { "add", "--all", "--", ".", ":(exclude).claude/worktrees" }, { env = env })
    local tree = vim.trim((git(dir, { "write-tree" }, { env = env })))
    return vim.trim((git(dir, { "commit-tree", tree, "-p", "HEAD", "-m", "snapshot" }, { env = env })))
  end)
  vim.uv.fs_unlink(temp_index)
  if not ok then
    error(result, 0)
  end
  return result
end

---Merges the checkout `source` into the checkout `target` in memory, to find what `target` is
---missing. Changes that `target` already has are left out, even if they are committed there.
---@param callback fun(changes?: worktree.Changes, err?: string)
function M.load(source, target, callback)
  coroutine.wrap(function()
    local ok, result = pcall(function()
      local ours = snapshot(target)
      local theirs = snapshot(source)
      local merged, code = git(
        target,
        { "merge-tree", "--write-tree", "--name-only", "--no-messages", ours, theirs },
        { ok_codes = { 0, 1 } }
      )
      local lines = vim.split(vim.trim(merged), "\n")
      if code == 1 then
        return { patch = "", conflicts = vim.list_slice(lines, 2) }
      end
      return { patch = git(target, { "diff-tree", "-r", "-p", "-M", "--binary", ours, lines[1] }), conflicts = {} }
    end)
    if ok then
      callback(result)
    else
      callback(nil, result)
    end
  end)()
end

---Applies a patch to the files in `target` and leaves the changes unstaged. Changes nothing if any
---part of the patch doesn't fit.
---@param callback fun(err?: string)
function M.apply(patch, target, callback)
  vim.system(
    { "git", "-C", target, "apply", "--whitespace=nowarn", "-" },
    { stdin = patch },
    vim.schedule_wrap(function(result)
      callback(result.code ~= 0 and vim.trim(result.stderr) or nil)
    end)
  )
end

return M
