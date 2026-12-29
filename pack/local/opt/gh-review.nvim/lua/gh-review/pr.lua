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

---Fetch the full PR item. snacks.gh refetches its reviews every time, so
---`pendingReview` is current; other fields may come from its cache.
---@async
---@param ref gh_review.Ref
---@param force? boolean refetch every field
---@return snacks.picker.gh.Item
function M.get(ref, force)
  return snacks.get_pr(ref, force)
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

---Tag a CodeDiff tab with the PR it reviews; `nil` forgets it.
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

---The PR being reviewed in the current tab: the one opened with `review()`,
---else the PR of the checked-out branch. Only CodeDiff tabs remember their
---PR: elsewhere the branch may change, so it is looked up every time.
---@async
---@return gh_review.Ref
function M.current()
  local tab = vim.api.nvim_get_current_tabpage()
  local ref = M.ref(tab)
  if ref then
    return ref
  end
  ref = snacks.current_pr(vim.uv.cwd() or ".")
  if codediff.is_diff_tab(tab) then
    M.set_ref(tab, ref)
  end
  return ref
end

---Remember the review state of a tab's PR for the statusline.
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

---The full item of the current tab's PR.
---@async
---@param force? boolean
---@return snacks.picker.gh.Item
function M.current_item(force)
  local tab = vim.api.nvim_get_current_tabpage()
  local item = M.get(M.current(), force)
  M.set_status(tab, item)
  return item
end

---The next CodeDiff explorer to open in `root` reviews `ref`.
---@param ref gh_review.Ref
---@param root string
function M.expect(ref, root)
  expected = { ref = ref, root = root, time = os.time() }
end

---Forget the PR expected by the next CodeDiff view (it failed to open).
function M.unexpect()
  expected = nil
end

---Is a PR of the repository at `root` waiting for its CodeDiff view?
---@param root string?
---@return boolean
function M.is_expected(root)
  local e = expected
  if not e or os.time() - e.time > config.options.pending_timeout then
    return false
  end
  local real = function(p)
    return vim.uv.fs_realpath(p) or vim.fs.normalize(p)
  end
  return not root or real(root) == real(e.root)
end

---The PR expected by a CodeDiff view that just opened in `tab`, if any.
---@param tab integer
---@param mode? string codediff view mode
---@return gh_review.Ref?
function M.take_expected(tab, mode)
  local e = expected
  if not e or mode and mode ~= "explorer" then
    return
  end
  local view = codediff.view(tab)
  local matches = M.is_expected(view and view.root)
  expected = nil
  return matches and e.ref or nil
end

return M
