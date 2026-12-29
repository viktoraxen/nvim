-- Review GitHub pull requests in CodeDiff.
--
-- This plugin checks a PR out, opens its merge-base diff in CodeDiff, shows
-- the PR's review comments in the diff, and posts comments on a cursor line
-- or selection from an editor opened inline below it. Fetching PRs and the
-- review actions (start, submit, approve, …) are snacks.gh's.
local M = {}

local did_setup = false

local function highlights()
  local links = {
    GhReviewComment = "DiagnosticVirtualTextInfo",
    GhReviewPending = "DiagnosticVirtualTextWarn",
    GhReviewOutdated = "Comment",
    GhReviewFileComments = "DiagnosticInfo",
    GhReviewFilePending = "DiagnosticWarn",
    GhReviewFileViewed = "DiagnosticOk",
    GhReviewFileChanged = "DiagnosticWarn",
    GhReviewStatus = "Comment",
    GhReviewStatusPending = "DiagnosticWarn",
    GhReviewEditorBorder = "FloatBorder",
    GhReviewEditorTitle = "FloatTitle",
  }
  for group, link in pairs(links) do
    vim.api.nvim_set_hl(0, group, { link = link, default = true })
  end
end

---Must run after snacks.nvim is set up.
---@param opts? gh_review.Config|{}
function M.setup(opts)
  local config = require("gh-review.config")
  config.setup(opts)
  if did_setup then
    return
  end
  did_setup = true

  local codediff = require("gh-review.codediff")
  local comments = require("gh-review.comments")
  local pr = require("gh-review.pr")
  local snacks = require("gh-review.snacks")
  local util = require("gh-review.util")
  local viewed = require("gh-review.viewed")

  local group = vim.api.nvim_create_augroup("gh_review", { clear = true })

  highlights()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    desc = "Define the highlights of gh-review",
    callback = highlights,
  })

  -- Remember which PR a CodeDiff tab is reviewing; show its comments and status
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = codediff.events.open,
    desc = "Load the comments and viewed files of the PR",
    callback = function(ev)
      local data = ev.data or {}
      local tab = data.tabpage
      local ref = tab and pr.take_expected(tab, data.mode)
      if ref then
        pr.set_ref(tab, ref)
        codediff.mark_review(tab)
        util.run(comments.load, tab)
        util.run(viewed.load, ref)
      end
    end,
  })

  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = codediff.events.close,
    desc = "Forget the PR of the tab",
    callback = function(ev)
      local tab = ev.data and ev.data.tabpage
      if tab then
        -- the tab may outlive the diff: forget its PR
        pr.set_ref(tab, nil)
        comments.detach(tab)
      end
    end,
  })

  vim.api.nvim_create_autocmd("TabClosed", {
    group = group,
    desc = "Forget the comments of closed tabs",
    callback = function()
      local open = {}
      for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
        open[tab] = true
      end
      comments.detach_closed(open)
    end,
  })

  comments.setup(group)
  require("gh-review.explorer").setup()
  snacks.on_refresh(comments.on_refresh)

  if config.options.snacks_action then
    snacks.add_action("gh_codediff_review", {
      desc = "Review in CodeDiff",
      title = "Checkout and review PR #{number} in CodeDiff",
      type = "pr",
      icon = " ",
      priority = 110,
      action = function(item, ctx)
        if ctx.picker and not ctx.picker.closed then
          ctx.picker:close()
        end
        M.review(item)
      end,
    })
  end
end

---Check out a PR with `gh pr checkout` and open it in CodeDiff.
---@param item snacks.picker.gh.Item|gh_review.Ref
function M.review(item)
  require("gh-review.open").review(item)
end

---Open the PR of the current branch in CodeDiff (no checkout).
function M.review_current()
  require("gh-review.open").review_current()
end

---Comment on the current line or visual selection of a diff pane, in your
---pending review (started if needed).
---@param range? {[1]: integer, [2]: integer} lines to comment on instead
function M.comment(range)
  require("gh-review.comment").comment(range)
end

---Show the full review threads on the cursor line.
function M.show_comments()
  require("gh-review.comments").show()
end

---Mark the file as viewed on GitHub, or unmark it: the one under the cursor in
---the explorer, else the one shown in the diff.
function M.toggle_viewed()
  require("gh-review.viewed").toggle()
end

---Refetch the review comments and viewed files of the current CodeDiff tab.
function M.reload_comments()
  require("gh-review.comments").reload()
end

---Start a pending review.
function M.start_review()
  require("gh-review.review").start()
end

---Submit the pending review, or approve/request changes/comment directly.
function M.submit_review()
  require("gh-review.review").submit()
end

---All snacks.gh actions for the reviewed PR.
function M.actions()
  require("gh-review.review").actions()
end

---Open the PR conversation in a new tab.
function M.open()
  require("gh-review.review").open()
end

---Statusline text and highlight group for the PR reviewed in the current tab.
---@return string? text, string? hl
function M.status()
  return require("gh-review.review").status()
end

return M
