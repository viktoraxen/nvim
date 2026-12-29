local util = require("gh-review.util")

---@class gh_review.Config
---@field pending_timeout integer seconds a PR waits for its CodeDiff view to open
---@field statusline boolean track the PR review status of CodeDiff tabs for `status()`
---@field comments {enabled: boolean, sign: string} review comments drawn in the diff
---@field explorer {enabled: boolean, comments: string, viewed: string, changed: string} badges on the files in the explorer
---@field editor {border: string, min_height: integer}
---@field snacks_action boolean add "Review in CodeDiff" to the snacks.gh actions menu
local defaults = {
  -- how long a PR waits for its CodeDiff view to open before it is forgotten,
  -- so a failed `:CodeDiff` does not tag the next, unrelated CodeDiff tab
  pending_timeout = 30,
  statusline = true,
  comments = {
    enabled = true,
    sign = "",
  },
  explorer = {
    enabled = true,
    comments = "\u{f075}", -- before the number of review comments
    viewed = "✓", -- marked as viewed
    changed = "●", -- changed since it was marked as viewed
  },
  editor = {
    border = "rounded",
    min_height = 3,
  },
  snacks_action = true,
}

local M = {}

---@type gh_review.Config
M.options = vim.deepcopy(defaults)

---@param opts? gh_review.Config|{}
function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  local sign = M.options.comments.sign
  if type(sign) ~= "string" or vim.fn.strdisplaywidth(sign) > 2 then
    util.warn("comments.sign must be at most 2 cells wide, using the default")
    M.options.comments.sign = defaults.comments.sign
  end
end

return M
