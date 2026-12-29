-- Checking out a PR and opening its diff in CodeDiff.
local codediff = require("gh-review.codediff")
local pr = require("gh-review.pr")
local snacks = require("gh-review.snacks")
local util = require("gh-review.util")

local M = {}

---Git remote that points at `repo` (owner/name), falling back to origin.
---@async
---@param root string
---@param repo string
---@return string
local function find_remote(root, repo)
  local out = util.git({ "remote", "-v" }, root)
  repo = repo:lower()
  for line in out:gmatch("[^\n]+") do
    local name, url = line:match("^(%S+)%s+(%S+)")
    url = url and url:lower():gsub("%.git$", ""):gsub("/$", "")
    if url and (vim.endswith(url, "/" .. repo) or vim.endswith(url, ":" .. repo)) then
      return name
    end
  end
  return "origin"
end

---@return string?
local function git_root()
  local root = vim.fs.root(vim.uv.cwd() or ".", ".git")
  if not root then
    util.error("Not inside a git repository")
  end
  return root
end

---Open the merge-base diff of the checked-out PR against its base branch.
---The right side is the working tree, so LSP and edits work as usual. Untracked
---files are left out.
---@async
---@param item snacks.picker.gh.Item
---@param root string
---@param remote string
local function open_diff(item, root, remote)
  util.git({ "fetch", "--quiet", remote, item.baseRefName }, root)
  local revs = vim.split(util.git({ "rev-parse", "FETCH_HEAD", "HEAD" }, root), "\n")
  local base, head = revs[1], revs[2]
  if head ~= item.headRefOid then
    util.warn(
      ("Local HEAD %s differs from PR head %s: comments on new lines may not map"):format(
        head:sub(1, 7),
        (item.headRefOid or "?"):sub(1, 7)
      )
    )
  end
  pr.expect({ repo = item.repo, number = item.number }, root)
  local ok, err = codediff.open_merge_base(root, base, pr.is_expected)
  if not ok then
    pr.unexpect()
    error("Could not open CodeDiff:\n" .. err, 0)
  end
end

---Fetch the PR and its git remote at the same time, then open the diff.
---@async
---@param ref gh_review.Ref
---@param root string
local function load_and_open(ref, root)
  local remote = vim.async.run(find_remote, root, ref.repo)
  local item = pr.get(ref)
  open_diff(item, root, vim.async.await(remote))
end

---Check out a PR with `gh pr checkout` and open it in CodeDiff.
---@param item snacks.picker.gh.Item|gh_review.Ref
function M.review(item)
  local root = git_root()
  if not root then
    return
  end
  local ref = { repo = item.repo, number = item.number }
  util.info(("Checking out PR #%d…"):format(ref.number))
  util.run(function()
    -- no timeout: a checkout may have to fetch a lot
    local args = { "pr", "checkout", tostring(ref.number), "--repo", ref.repo }
    util.wrap_error(("`gh %s` failed:"):format(table.concat(args, " ")), snacks.gh, args, { cwd = root })
    load_and_open(ref, root)
  end)
end

---Open the PR of the current branch in CodeDiff (no checkout).
function M.review_current()
  local root = git_root()
  if not root then
    return
  end
  util.run(function()
    load_and_open(pr.current(), root)
  end)
end

return M
