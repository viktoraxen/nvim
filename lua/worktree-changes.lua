local git = require("git")

local M = {}

---@class worktree.Changes
---@field patch string What applying would change in the target, empty if nothing
---@field conflicts string[] Files that both sides changed in different ways
---@field submodules string[] Changed submodules, which aren't in the patch since git can't apply them

local function split_nul(output)
  return vim.split(output, "\0", { trimempty = true })
end

---Commits everything in the checkout, uncommitted and untracked files included, without touching
---its index, files or branch. The commit isn't referenced by anything, so git cleans it up later.
---@param worktree worktrees.Worktree
local function snapshot(worktree)
  local dir = worktree.path
  -- Adding the files would mark conflicts as resolved
  if git.await(dir, { "ls-files", "--unmerged" }) ~= "" then
    error(("`%s` has unresolved merge conflicts"):format(worktree.name), 0)
  end

  local index = vim.trim((git.await(dir, { "rev-parse", "--path-format=absolute", "--git-path", "index" })))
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
  local add = { "add", "--all", "--", "." }
  for _, nested in ipairs(worktree.nested) do
    -- Git would add other worktrees as submodules
    table.insert(add, ":(exclude,literal)" .. nested)
  end
  local ok, result = pcall(function()
    git.await(dir, add, { env = env })
    local tree = vim.trim((git.await(dir, { "write-tree" }, { env = env })))
    return vim.trim((git.await(dir, { "commit-tree", tree, "-p", "HEAD", "-m", "snapshot" }, { env = env })))
  end)
  vim.uv.fs_unlink(temp_index)
  if not ok then
    error(result, 0)
  end
  return result
end

local function find_submodules(dir, from, to)
  local submodules = {}
  -- Each change is ":<old mode> <new mode> <old hash> <new hash> <status>", then the path
  local fields = split_nul((git.await(dir, { "diff-tree", "-r", "-z", "--no-renames", from, to })))
  for i = 1, #fields, 2 do
    if fields[i]:find("^:160000 ") or fields[i]:find("^:%d+ 160000 ") then
      table.insert(submodules, fields[i + 1])
    end
  end
  return submodules
end

---Merges the checkout `source` into the checkout `target` in memory, to find what `target` is
---missing. Changes that `target` already has are left out, even if they are committed there.
---@param source worktrees.Worktree
---@param target worktrees.Worktree
---@param callback fun(changes?: worktree.Changes, err?: string)
function M.load(source, target, callback)
  git.async(function()
    local dir = target.path
    local ours = snapshot(target)
    local theirs = snapshot(source)
    local merged, code = git.await(
      dir,
      { "merge-tree", "--write-tree", "--name-only", "--no-messages", "-z", ours, theirs },
      { ok_codes = { 0, 1 } }
    )
    local fields = split_nul(merged)
    if code == 1 then
      return { patch = "", conflicts = vim.list_slice(fields, 2), submodules = {} }
    end
    local diff = { "diff-tree", "-r", "-p", "-M", "--binary", "--ignore-submodules=all", ours, fields[1] }
    return {
      patch = git.await(dir, diff),
      conflicts = {},
      submodules = find_submodules(dir, ours, fields[1]),
    }
  end, callback)
end

---Applies a patch to the files in `target` and leaves the changes unstaged. Changes nothing if any
---part of the patch doesn't fit, but can stop halfway if a file can't be written.
---@param target worktrees.Worktree
---@param callback fun(err?: string)
function M.apply(patch, target, callback)
  local function apply(...)
    git.await(target.path, { "apply", "--whitespace=nowarn", ... }, { stdin = patch })
  end

  git.async(function()
    local fits, err = pcall(apply, "--check", "-")
    if not fits then
      error("Nothing was applied:\n" .. err, 0)
    end
    local applied, write_err = pcall(apply, "-")
    if not applied then
      error("Failed while applying, some files may have changed:\n" .. write_err, 0)
    end
  end, function(_, err)
    callback(err)
  end)
end

return M
