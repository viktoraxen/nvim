-- Pending reviews, snacks.gh actions on the reviewed PR, and its status.
local pr = require("gh-review.pr")
local snacks = require("gh-review.snacks")
local util = require("gh-review.util")

local M = {}

-- No `force` below: snacks.gh refetches a PR's reviews on every lookup, so
-- `pendingReview` is current without refetching everything else.

--- Start a pending review: comments then collect into it until submitted.
function M.start()
  local win = vim.api.nvim_get_current_win()
  util.run(function()
    local item = pr.current_item()
    if item.pendingReview then
      return util.info(("You already have a pending review on PR #%d"):format(item.number))
    end
    snacks.run_action("gh_start_review", item, win)
  end)
end

--- Submit the pending review, or review directly when there is none.
function M.submit()
  local win = vim.api.nvim_get_current_win()
  util.run(function()
    local item = pr.current_item()
    if item.pendingReview then
      return snacks.run_action("gh_submit_review", item, win)
    end
    local choices = { "gh_approve", "gh_request_changes", "gh_review" }
    -- wrapped, since a picker returned by `vim.ui.select` would be closed again by `await`
    local _, idx = vim.async.await(function(done)
      vim.ui.select({ "Approve", "Request Changes", "Comment" }, {
        prompt = ("Review PR #%d"):format(item.number),
      }, done)
    end)
    if idx then
      snacks.run_action(choices[idx], item, win)
    end
  end)
end

--- All snacks.gh actions for the PR (merge, labels, reactions, …).
function M.actions()
  local win = vim.api.nvim_get_current_win()
  util.run(function()
    snacks.run_action("gh_actions", pr.current_item(), win)
  end)
end

--- Open the PR conversation (description, comments, reviews) in a new tab.
function M.open()
  util.run(function()
    local ref = pr.current()
    vim.cmd.tabedit(("gh://%s/pr/%d"):format(ref.repo, ref.number))
  end)
end

--- Statusline text for the PR reviewed in the current tab, if any.
---@return string? text, string? hl
function M.status()
  local st = vim.t.gh_review_status ---@type gh_review.Status?
  if not st then
    return
  end
  if st.pending then
    local n = st.comments
    return ("  Reviewing PR #%d · %d pending comment%s"):format(st.number, n, n == 1 and "" or "s"),
      "GhReviewStatusPending"
  end
  return ("  PR #%d · no review in progress"):format(st.number), "GhReviewStatus"
end

return M
