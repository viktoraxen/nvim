local git = require("git")

local M = {}

---@class worktrees.Worktree
---@field path string
---@field name string
---@field repo string Path of the main checkout, works even if this worktree's directory is gone
---@field head? string Commit that was checked out when listed
---@field branch? string Nil if detached
---@field main boolean
---@field current boolean Nvim is in this worktree
---@field lock_reason? string Nil if not locked, can be empty
---@field nested string[] Other worktrees inside this one, relative to it

---@class worktrees.Risks What removing a worktree would lose or override
---@field files integer Uncommitted and untracked files
---@field commits integer Commits that aren't on any branch or tag
---@field ignored integer Ignored files and directories
---@field lock_reason? string
---@field state string Differs if anything that would be lost has changed

local function is_directory(path)
  return vim.fn.isdirectory(path) == 1
end

---All worktrees of the repo that `dir` is in. Git lists the main checkout first.
---@async
---@return worktrees.Worktree[]? worktrees, string? err
function M.list(dir)
  local cwd = vim.fn.getcwd() -- empty if the directory was deleted
  local current = cwd ~= "" and vim.fs.root(cwd, ".git") or nil
  local ok, output = pcall(git.run, dir, { "worktree", "list", "--porcelain", "-z" })
  if not ok then
    return nil, output
  end

  local worktrees = {}
  local worktree
  for line in vim.gsplit(output, "\0") do
    local key, value = line:match("^(%S+) ?(.*)$")
    if key == "worktree" then
      worktree = {
        path = value,
        name = vim.fs.basename(value),
        repo = worktrees[1] and worktrees[1].path or value,
        main = #worktrees == 0,
        current = value == current,
      }
      table.insert(worktrees, worktree)
    elseif key == "HEAD" then
      worktree.head = value
    elseif key == "branch" then
      worktree.branch = value:gsub("^refs/heads/", "")
    elseif key == "locked" then
      worktree.lock_reason = value
    end
  end

  for _, outer in ipairs(worktrees) do
    outer.nested = {}
    for _, inner in ipairs(worktrees) do
      if inner ~= outer and is_directory(inner.path) then
        table.insert(outer.nested, vim.fs.relpath(outer.path, inner.path))
      end
    end
  end
  return worktrees
end

---A file in the worktree with unsaved changes in nvim, relative to the worktree.
---@param worktree worktrees.Worktree
---@return string?
function M.find_unsaved(worktree)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if name ~= "" and vim.bo[buf].modified and vim.bo[buf].buftype == "" then
      local file = vim.fs.relpath(worktree.path, vim.uv.fs_realpath(name) or name)
      local in_nested = file
        and vim.iter(worktree.nested):any(function(nested)
          return vim.fs.relpath(nested, file) ~= nil
        end)
      if file and not in_nested then
        return file
      end
    end
  end
end

---Counts what git status reports. The state also has the size and time of each file, to notice
---when a file that was already changed is changed again.
---@async
local function check_files(path)
  local status = git.run(path, {
    "status",
    "--porcelain",
    "-z",
    "--untracked-files=all",
    "--ignored=matching",
    "--ignore-submodules=none",
  })
  local files, ignored, state = 0, 0, { status }
  local entries = vim.gsplit(status, "\0")
  for entry in entries do
    local code, file = entry:match("^(..) (.+)$")
    if code == "!!" then
      ignored = ignored + 1
    elseif code then
      files = files + 1
      local stat = vim.uv.fs_lstat(vim.fs.joinpath(path, file))
      if stat then
        table.insert(state, ("%d %d.%d"):format(stat.size, stat.mtime.sec, stat.mtime.nsec))
      end
      if code:find("[RC]") then
        entries() -- The old name
      end
    end
  end
  return files, ignored, table.concat(state, "\n")
end

---The commits that only a detached HEAD keeps, one per line.
---@async
local function find_loose_commits(worktree)
  local dir, head = worktree.repo, worktree.head
  if is_directory(worktree.path) then
    local _, code = git.run(worktree.path, { "symbolic-ref", "--quiet", "HEAD" }, { ok_codes = { 0, 1 } })
    if code == 0 then
      return ""
    end
    dir, head = worktree.path, "HEAD"
  elseif worktree.branch then
    return ""
  end
  return git.run(dir, { "rev-list", head, "--not", "--branches", "--tags", "--remotes" })
end

---Finds what removing the worktree would lose. Returns an error if it can't or shouldn't be removed.
---@async
---@param worktree worktrees.Worktree
---@return worktrees.Risks? risks, string? err
function M.check(worktree)
  if worktree.main then
    return nil, "Cannot remove the main checkout"
  elseif worktree.current then
    return nil, "Cannot remove the worktree nvim is in"
  end

  -- It may have been locked or got worktrees inside it since it was listed
  local worktrees, err = M.list(worktree.repo)
  if not worktrees then
    return nil, err
  end
  local path = worktree.path
  worktree = vim.iter(worktrees):find(function(other)
    return other.path == path
  end)
  if not worktree then
    return nil, "Not a worktree anymore: " .. path
  elseif #worktree.nested > 0 then
    return nil, "Cannot remove, it has other worktrees inside:\n" .. table.concat(worktree.nested, "\n")
  end

  local ok, result = pcall(function()
    local files, ignored, state = 0, 0, ""
    if is_directory(path) then
      files, ignored, state = check_files(path)
    end
    local commits = find_loose_commits(worktree)
    return {
      files = files,
      commits = select(2, commits:gsub("\n", "")),
      ignored = ignored,
      lock_reason = worktree.lock_reason,
      state = table.concat({ state, commits, worktree.lock_reason or "unlocked" }, "\n"),
    }
  end)
  if not ok then
    return nil, "Cannot tell what would be lost:\n" .. result
  end

  -- Last, since buffers can change while git runs
  local unsaved = M.find_unsaved(worktree)
  if unsaved then
    return nil, ("Cannot remove, `%s` has unsaved changes"):format(unsaved)
  end
  return result
end

---Removes the worktree but keeps its branch. Only overrides git's own checks for the given risks.
---Throws if git fails.
---@async
---@param worktree worktrees.Worktree
---@param risks worktrees.Risks From M.check
function M.remove(worktree, risks)
  -- Without this setting, git's own check could miss untracked files
  local args = { "-c", "status.showUntrackedFiles=normal", "worktree", "remove" }
  if risks.lock_reason then
    -- Git wants --force twice for a locked worktree
    vim.list_extend(args, { "--force", "--force" })
  elseif risks.files > 0 then
    table.insert(args, "--force")
  end
  vim.list_extend(args, { "--", worktree.path })

  git.run(worktree.repo, args)
end

return M
