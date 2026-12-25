-- Commenting on lines of the CodeDiff view.
local codediff = require("gh-review.codediff")
local editor = require("gh-review.editor")
local pr = require("gh-review.pr")
local snacks = require("gh-review.snacks")
local util = require("gh-review.util")

local M = {}

---@class gh_review.Location
---@field path string
---@field side "LEFT"|"RIGHT"
---@field line integer last line of the range
---@field start_line? integer first line, for a multi-line range
---@field code string[] the commented lines

--- File and side (LEFT = old, RIGHT = new) of the diff pane under the cursor.
---@return {path: string, side: "LEFT"|"RIGHT"}?
function M.pane()
  local view = codediff.view()
  if not view then
    return util.error("Not in a CodeDiff view")
  end
  local side = codediff.side_of(view, vim.api.nvim_get_current_win())
  if not side then
    return util.error("Move the cursor into a diff pane")
  end
  if view.path == "" then
    return util.error("No file selected in CodeDiff")
  end
  return { path = view.path, side = side }
end

--- Where the cursor/selection sits in the diff, in GitHub review terms.
---@param range? {[1]: integer, [2]: integer} lines, else the cursor line or visual selection
---@return gh_review.Location?
local function location(range)
  local pane = M.pane()
  if not pane then
    return
  end
  local l1, l2 = vim.fn.line("v"), vim.fn.line(".")
  if range then
    l1, l2 = range[1], range[2]
  elseif not util.in_visual() then
    l1 = l2
  end
  local from, to = math.min(l1, l2), math.max(l1, l2)
  return {
    path = pane.path,
    side = pane.side,
    line = to,
    start_line = from ~= to and from or nil,
    code = vim.api.nvim_buf_get_lines(0, from - 1, to, false),
  }
end

-- Adds a thread to the pending review
local ADD_THREAD = [[
  mutation($reviewId: ID!, $body: String!, $path: String!, $line: Int!, $side: DiffSide!, $startLine: Int, $startSide: DiffSide) {
    addPullRequestReviewThread(input: {
      pullRequestReviewId: $reviewId, body: $body, path: $path,
      line: $line, side: $side, startLine: $startLine, startSide: $startSide
    }) { thread { id } }
  }
]]

-- Starts a pending review with the comment as its first thread
local START_REVIEW = [[
  mutation($prId: ID!, $commit: GitObjectID!, $body: String!, $path: String!, $line: Int!, $side: DiffSide!, $startLine: Int, $startSide: DiffSide) {
    addPullRequestReview(input: {
      pullRequestId: $prId, commitOID: $commit,
      threads: [{ body: $body, path: $path, line: $line, side: $side, startLine: $startLine, startSide: $startSide }]
    }) { pullRequestReview { id } }
  }
]]

---@param loc gh_review.Location
local function title(loc)
  local s = loc.side:sub(1, 1)
  if loc.start_line then
    return ("Comment on %s lines %s%d to %s%d"):format(loc.path, s, loc.start_line, s, loc.line)
  end
  return ("Comment on %s line %s%d"):format(loc.path, s, loc.line)
end

--- Post `body` at `loc` into your pending review on the PR, starting one if
--- there is none. Which of the two is decided now, from a fresh fetch, so a
--- review started or submitted meanwhile (here or on GitHub) is respected.
---@param ref gh_review.Ref
---@param loc gh_review.Location
---@param body string
---@param done fun(ok: boolean)
local function post(ref, loc, body, done)
  local variables = {
    body = body,
    path = loc.path,
    side = loc.side,
    line = loc.line,
    startLine = loc.start_line,
    startSide = loc.start_line and loc.side or nil,
  }
  local function send(item, query, success)
    snacks.graphql(query, variables, function()
      util.info(success)
      done(true)
      snacks.refresh(item) -- updates snacks.gh, and through it our comments
    end, function(err)
      util.error("Could not post the comment:\n" .. err)
      done(false)
    end)
  end

  pr.get(ref, function(item)
    if item.pendingReview then
      variables.reviewId = item.pendingReview.id
      return send(item, ADD_THREAD, "Comment added to your pending review")
    end
    -- the review is started on the PR's current head
    pr.get(ref, function(fresh)
      variables.prId = fresh.id
      variables.commit = fresh.headRefOid
      send(
        fresh,
        START_REVIEW,
        ("Started a pending review on PR #%d: only you can see it until you submit it"):format(fresh.number)
      )
    end, true)
  end)
end

--- Comment on the current line or visual selection of the CodeDiff view.
--- Always posts into your pending review, starting one if needed, so nothing
--- is visible to others until the review is submitted.
--- The editor opens inline below the line.
---@param range? {[1]: integer, [2]: integer} lines to comment on
function M.comment(range)
  local loc = location(range)
  if not loc then
    return
  end
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_get_current_buf()
  if util.in_visual() then
    vim.cmd("normal! \27")
  end

  pr.current(function(ref)
    -- the PR lookup may have taken a moment: is the pane still showing that file?
    if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then
      return
    end

    local template, strip
    -- Multi-line selection on the new side: prefill a suggestion, dropped again if left untouched
    if loc.start_line and loc.side == "RIGHT" then
      template = ("\n```suggestion\n%s\n```\n"):format(table.concat(loc.code, "\n"))
      strip = function(body)
        local i, j = body:find(template, 1, true)
        return i and (body:sub(1, i - 1) .. body:sub(j + 1)) or body
      end
    end

    editor.open(win, {
      key = ("%s#%d:%s:%s:%s-%d"):format(ref.repo, ref.number, loc.path, loc.side, loc.start_line or "", loc.line),
      title = title(loc),
      template = template,
      line = loc.line,
      submit = function(body, done)
        body = strip and strip(body) or body
        if not body:find("%S") then
          util.warn("Comment is empty")
          return done(false)
        end
        post(ref, loc, body, done)
      end,
    })
  end)
end

return M
