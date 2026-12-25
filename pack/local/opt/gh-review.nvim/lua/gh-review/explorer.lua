-- Badges on the files of the CodeDiff explorer: review comments, and whether
-- the file is marked as viewed.
local codediff = require("gh-review.codediff")
local comments = require("gh-review.comments")
local config = require("gh-review.config")
local pr = require("gh-review.pr")
local viewed = require("gh-review.viewed")

local M = {}

--- Segments shown before the status of a file.
---@param tab integer
---@param path string
---@return {text: string, hl: string}[]
local function badges(tab, path)
  local ref = pr.ref(tab)
  if not ref then
    return {}
  end
  local icons = config.options.explorer
  local segments = {}

  local count = comments.count(tab, path)
  if count then
    segments[#segments + 1] = {
      text = ("%s %d "):format(icons.comments, count.total),
      hl = count.pending and "GhReviewFilePending" or "GhReviewFileComments",
    }
  end

  -- always the same width, so the comments of all files line up
  local width = math.max(vim.fn.strdisplaywidth(icons.viewed), vim.fn.strdisplaywidth(icons.changed)) + 1
  local state = viewed.get(ref, path)
  local icon = state == "VIEWED" and icons.viewed or state == "DISMISSED" and icons.changed or ""
  segments[#segments + 1] = {
    text = icon .. (" "):rep(width - vim.fn.strdisplaywidth(icon)),
    hl = state == "DISMISSED" and "GhReviewFileChanged" or "GhReviewFileViewed",
  }
  return segments
end

function M.setup()
  if config.options.explorer.enabled then
    codediff.set_badges(badges)
  end
end

return M
