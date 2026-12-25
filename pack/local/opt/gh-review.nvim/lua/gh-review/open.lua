-- Checking out a PR and opening its diff in CodeDiff.
local codediff = require("gh-review.codediff")
local pr = require("gh-review.pr")
local snacks = require("gh-review.snacks")
local util = require("gh-review.util")

local M = {}

--- Git remote that points at `repo` (owner/name), falling back to origin.
---@param root string
---@param repo string
---@param cb fun(remote: string)
local function find_remote(root, repo, cb)
  util.git({ "remote", "-v" }, root, function(out)
    repo = repo:lower()
    for line in out:gmatch("[^\n]+") do
      local name, url = line:match("^(%S+)%s+(%S+)")
      url = url and url:lower():gsub("%.git$", ""):gsub("/$", "")
      if url and (url:sub(-#repo - 1) == "/" .. repo or url:sub(-#repo - 1) == ":" .. repo) then
        return cb(name)
      end
    end
    cb("origin")
  end)
end

---@return string?
local function git_root()
  local root = Snacks.git.get_root(vim.uv.cwd() or ".")
  if not root then
    util.error("Not inside a git repository")
  end
  return root
end

--- Open the merge-base diff of the checked-out PR against its base branch.
--- The right side is the working tree, so LSP and edits work as usual.
---@param item snacks.picker.gh.Item
---@param root string
---@param remote string
local function open_diff(item, root, remote)
  util.git({ "fetch", "--quiet", remote, item.baseRefName }, root, function()
    util.git({ "rev-parse", "FETCH_HEAD", "HEAD" }, root, function(out)
      local revs = vim.split(out, "\n")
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
      local ok, err = codediff.open_merge_base(root, base)
      if not ok then
        pr.unexpect()
        util.error("Could not open CodeDiff:\n" .. err)
      end
    end)
  end)
end

--- Fetch the PR and its git remote at the same time, then open the diff.
---@param ref gh_review.Ref
---@param root string
local function load_and_open(ref, root)
  local item, remote ---@type snacks.picker.gh.Item?, string?
  local function join()
    if item and remote then
      open_diff(item, root, remote)
    end
  end
  pr.get(ref, function(it)
    item = it
    join()
  end)
  find_remote(root, ref.repo, function(r)
    remote = r
    join()
  end)
end

--- Check out a PR with `gh pr checkout` and open it in CodeDiff.
---@param item snacks.picker.gh.Item|gh_review.Ref
function M.review(item)
  local root = git_root()
  if not root then
    return
  end
  local ref = { repo = item.repo, number = item.number }
  util.info(("Checking out PR #%d…"):format(ref.number))
  -- no timeout: a checkout may have to fetch a lot
  snacks.gh({ "pr", "checkout", tostring(ref.number), "--repo", ref.repo }, { cwd = root }, function()
    load_and_open(ref, root)
  end)
end

--- Open the PR of the current branch in CodeDiff (no checkout).
function M.review_current()
  local root = git_root()
  if not root then
    return
  end
  pr.current(function(ref)
    load_and_open(ref, root)
  end)
end

return M
