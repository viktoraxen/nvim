-- Which PR a tab is reviewing, and fetching it.
local codediff = require("gh-review.codediff")
local config = require("gh-review.config")
local snacks = require("gh-review.snacks")

local M = {}

---@class gh_review.Ref
---@field repo string owner/name
---@field number integer

---@class gh_review.Status
---@field number integer
---@field pending boolean
---@field comments integer comments in the pending review

---@type {ref: gh_review.Ref, root: string, time: integer}?
local expected -- PR whose CodeDiff view is being opened

--- Fetch the full PR item. snacks.gh refetches its reviews every time, so
--- `pendingReview` is current; other fields may come from its cache.
---@param ref gh_review.Ref
---@param cb fun(item: snacks.picker.gh.Item)
---@param force? boolean refetch every field
function M.get(ref, cb, force)
  snacks.get_pr(ref, cb, force)
end

---@param a gh_review.Ref?
---@param b gh_review.Ref?
---@return boolean
function M.same(a, b)
  return a ~= nil and b ~= nil and a.repo == b.repo and a.number == b.number
end

---@param tab integer
---@return gh_review.Ref?
function M.ref(tab)
  return vim.api.nvim_tabpage_is_valid(tab) and vim.t[tab].gh_review or nil
end

--- Tag a CodeDiff tab with the PR it reviews; `nil` forgets it.
---@param tab integer
---@param ref gh_review.Ref?
function M.set_ref(tab, ref)
  if not vim.api.nvim_tabpage_is_valid(tab) then
    return
  end
  vim.t[tab].gh_review = ref
  if not ref then
    vim.t[tab].gh_review_status = nil
  end
end

--- The PR being reviewed in the current tab: the one opened with `review()`,
--- else the PR of the checked-out branch. Only CodeDiff tabs remember their
--- PR: elsewhere the branch may change, so it is looked up every time.
---@param cb fun(ref: gh_review.Ref)
function M.current(cb)
  local tab = vim.api.nvim_get_current_tabpage()
  local ref = M.ref(tab)
  if ref then
    return cb(ref)
  end
  snacks.current_pr(vim.uv.cwd() or ".", function(found)
    if codediff.is_diff_tab(tab) then
      M.set_ref(tab, found)
    end
    cb(found)
  end)
end

--- Remember the review state of a tab's PR for the statusline.
---@param tab integer
---@param item snacks.picker.gh.Item
function M.set_status(tab, item)
  if not config.options.statusline or not M.same(M.ref(tab), item) then
    return
  end
  local review = item.pendingReview
  vim.t[tab].gh_review_status = {
    number = item.number,
    pending = review ~= nil,
    comments = review and #(review.comments or {}) or 0,
  } --[[@as gh_review.Status]]
  vim.cmd.redrawstatus()
end

--- Run `cb` with the full item of the current tab's PR.
---@param cb fun(item: snacks.picker.gh.Item)
---@param force? boolean
function M.with_item(cb, force)
  local tab = vim.api.nvim_get_current_tabpage()
  M.current(function(ref)
    M.get(ref, function(item)
      M.set_status(tab, item)
      cb(item)
    end, force)
  end)
end

--- The next CodeDiff explorer to open in `root` reviews `ref`.
---@param ref gh_review.Ref
---@param root string
function M.expect(ref, root)
  expected = { ref = ref, root = root, time = os.time() }
end

--- Forget the PR expected by the next CodeDiff view (it failed to open).
function M.unexpect()
  expected = nil
end

--- The PR expected by a CodeDiff view that just opened in `tab`, if any.
---@param tab integer
---@param mode? string codediff view mode
---@return gh_review.Ref?
function M.take_expected(tab, mode)
  local e = expected
  if not e or mode and mode ~= "explorer" then
    return
  end
  expected = nil
  if os.time() - e.time > config.options.pending_timeout then
    return
  end
  local ok, cd = pcall(require, "codediff")
  local sess = ok and cd.get_session(tab)
  local root = sess and sess.git_root
  local real = function(p)
    return vim.uv.fs_realpath(p) or vim.fs.normalize(p)
  end
  if root and real(root) ~= real(e.root) then
    return
  end
  return e.ref
end

return M
