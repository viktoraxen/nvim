-- Marking files as reviewed: GitHub's per-file "Viewed" checkbox, so the marks
-- are shared with the "Files changed" page of the PR.
local codediff = require("gh-review.codediff")
local pr = require("gh-review.pr")
local snacks = require("gh-review.snacks")
local util = require("gh-review.util")

local M = {}

---@alias gh_review.ViewedState "VIEWED"|"UNVIEWED"|"DISMISSED" DISMISSED: changed since it was viewed

---@class gh_review.ViewedFiles
---@field id string PR node id
---@field files table<string, gh_review.ViewedState> path -> state on GitHub
---@field want table<string, boolean> path -> mark being sent to GitHub
---@field sent table<string, gh_review.ViewedState> marks saved since the last load started

---@type table<string, gh_review.ViewedFiles> by PR
local state = {}

local FILES = [[
  query($owner: String!, $name: String!, $number: Int!, $after: String) {
    repository(owner: $owner, name: $name) {
      pullRequest(number: $number) {
        id
        files(first: 100, after: $after) {
          nodes { path viewerViewedState }
          pageInfo { hasNextPage endCursor }
        }
      }
    }
  }
]]

local MARK = [[
  mutation($id: ID!, $path: String!) {
    markFileAsViewed(input: { pullRequestId: $id, path: $path }) { clientMutationId }
  }
]]

local UNMARK = [[
  mutation($id: ID!, $path: String!) {
    unmarkFileAsViewed(input: { pullRequestId: $id, path: $path }) { clientMutationId }
  }
]]

---@param ref gh_review.Ref
local function key(ref)
  return ("%s#%d"):format(ref.repo, ref.number)
end

--- Redraw the explorer of every tab reviewing `ref`.
---@param ref gh_review.Ref
local function redraw(ref)
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    if pr.same(pr.ref(tab), ref) then
      codediff.redraw_explorer(tab)
    end
  end
end

--- (Re)load which files of a PR are viewed.
---@param ref gh_review.Ref
---@param cb? fun() called once loaded
function M.load(ref, cb)
  local owner, name = ref.repo:match("^([^/]+)/(.+)$")
  local files = {} ---@type table<string, gh_review.ViewedState>
  if state[key(ref)] then
    state[key(ref)].sent = {}
  end

  local function page(after)
    local variables = { owner = owner, name = name, number = ref.number, after = after }
    snacks.graphql(FILES, variables, function(data)
      local pull = data.repository.pullRequest
      for _, file in ipairs(pull.files.nodes) do
        files[file.path] = file.viewerViewedState
      end
      if pull.files.pageInfo.hasNextPage then
        return page(pull.files.pageInfo.endCursor)
      end
      local st = state[key(ref)] or { want = {}, sent = {} }
      st.id = pull.id
      -- a mark saved while loading is newer than what was loaded
      st.files = vim.tbl_extend("force", files, st.sent)
      state[key(ref)] = st
      redraw(ref)
      if cb then
        cb()
      end
    end, function(err)
      util.error("Could not load the viewed files:\n" .. err)
    end)
  end
  page()
end

--- Viewed state of a file, including a mark still being sent.
---@param ref gh_review.Ref
---@param path string
---@return gh_review.ViewedState? nil when unknown, or not a file of the PR
function M.get(ref, path)
  local st = state[key(ref)]
  if not st then
    return
  end
  if st.want[path] ~= nil then
    return st.want[path] and "VIEWED" or "UNVIEWED"
  end
  return st.files[path]
end

--- Send the wanted mark of `path`, one request at a time so that quick toggles
--- cannot reach GitHub out of order.
---@param ref gh_review.Ref
---@param st gh_review.ViewedFiles
---@param path string
local function send(ref, st, path)
  local want = st.want[path]
  snacks.graphql(want and MARK or UNMARK, { id = st.id, path = path }, function()
    st.files[path] = want and "VIEWED" or "UNVIEWED"
    st.sent[path] = st.files[path]
    if st.want[path] ~= want then
      return send(ref, st, path) -- toggled again meanwhile
    end
    st.want[path] = nil
    redraw(ref)
  end, function(err)
    st.want[path] = nil
    redraw(ref)
    util.error(("Could not update the viewed state of %s:\n%s"):format(path, err))
  end)
end

---@param ref gh_review.Ref
---@param path string
local function toggle(ref, path)
  local st = state[key(ref)]
  local current = M.get(ref, path)
  if not current then
    return util.warn(("%s is not a changed file of PR #%d"):format(path, ref.number))
  end
  local sending = st.want[path] ~= nil
  st.want[path] = current ~= "VIEWED"
  redraw(ref)
  if not sending then
    send(ref, st, path)
  end
end

--- Mark a file as viewed on GitHub, or unmark it: the file under the cursor in
--- the explorer, else the file shown in the diff.
function M.toggle()
  local view = codediff.view()
  if not view then
    return util.error("Not in a CodeDiff view")
  end
  local path = view.path
  if codediff.in_explorer() then
    path = codediff.explorer_file() or ""
  end
  if path == "" then
    return util.error("No file selected in CodeDiff")
  end
  pr.current(function(ref)
    if state[key(ref)] then
      return toggle(ref, path)
    end
    M.load(ref, function()
      toggle(ref, path)
    end)
  end)
end

return M
