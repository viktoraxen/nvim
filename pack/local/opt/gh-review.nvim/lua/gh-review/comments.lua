-- Review comments shown in the diff.
local codediff = require("gh-review.codediff")
local comment = require("gh-review.comment")
local config = require("gh-review.config")
local pr = require("gh-review.pr")
local util = require("gh-review.util")
local viewed = require("gh-review.viewed")

local M = {}

local ns = vim.api.nvim_create_namespace("gh_review_comments")

---@class gh_review.Comment
---@field comment table snacks.gh review comment
---@field pending boolean part of an unsubmitted review
---@field mine boolean written by you
---@field outdated boolean the line no longer exists in the PR head

---@alias gh_review.Index table<"LEFT"|"RIGHT", table<string, table<integer, gh_review.Comment[]>>> side -> path -> line -> comments

---@class gh_review.Count
---@field total integer
---@field pending boolean some are part of an unsubmitted review

---@class gh_review.Panes
---@field LEFT? integer old side buffer, nil in the inline layout
---@field RIGHT? integer new side buffer
---@field path string

---@class gh_review.State
---@field ref gh_review.Ref
---@field item snacks.picker.gh.Item kept, as snacks.gh only caches items weakly
---@field index gh_review.Index
---@field counts table<string, gh_review.Count> by path
---@field drawn table<integer, true> buffers with comments drawn

---@type table<integer, gh_review.State>
local state = {}

---Diff panes of each CodeDiff tab, as of its last render.
---@type table<integer, gh_review.Panes>
local panes = {}

---Review comments of a PR by side, path and line.
---@param item snacks.picker.gh.Item
---@return gh_review.Index
local function index_comments(item)
  local sides = {} ---@type table<string, string>
  for _, thread in ipairs(item.reviewThreads or {}) do
    for _, c in ipairs(thread.comments or {}) do
      sides[c.id] = thread.diffSide
    end
  end
  local index = { LEFT = {}, RIGHT = {} }
  for _, review in ipairs(item.reviews or {}) do
    for _, c in ipairs(review.comments or {}) do
      local line = c.line or c.originalLine
      if c.path and line then
        local by_path = index[sides[c.id] or "RIGHT"]
        by_path[c.path] = by_path[c.path] or {}
        local list = by_path[c.path][line] or {}
        by_path[c.path][line] = list
        table.insert(list, {
          comment = c,
          pending = review.state == "PENDING",
          mine = review.viewerDidAuthor == true,
          outdated = c.line == nil,
        })
      end
    end
  end
  for _, by_path in pairs(index) do
    for _, lines in pairs(by_path) do
      for _, list in pairs(lines) do
        table.sort(list, function(a, b)
          return (a.comment.created or 0) < (b.comment.created or 0)
        end)
      end
    end
  end
  return index
end

---Number of review comments on each file, including the ones on the file as a
---whole, which have no line to be drawn on.
---@param item snacks.picker.gh.Item
---@return table<string, gh_review.Count>
local function count_comments(item)
  local counts = {}
  for _, review in ipairs(item.reviews or {}) do
    for _, c in ipairs(review.comments or {}) do
      if c.path then
        local count = counts[c.path] or { total = 0, pending = false }
        counts[c.path] = count
        count.total = count.total + 1
        count.pending = count.pending or review.state == "PENDING"
      end
    end
  end
  return counts
end

---@param c gh_review.Comment
local function author(c)
  return c.mine and "you" or (c.comment.author and c.comment.author.login or "ghost")
end

---One-line summary of a thread for the end of the line.
---@param list gh_review.Comment[]
---@return string text, string hl
local function summary(list)
  local first = list[1]
  local body = (first.comment.body or ""):gsub("```suggestion.-```", "[suggested change]")
  body = vim.trim(body:match("^%s*([^\n]*)") or "")
  local text = ("%s: %s"):format(author(first), body)
  if #list > 1 then
    text = text .. (" (+%d)"):format(#list - 1)
  end
  for _, c in ipairs(list) do
    if c.pending then
      return "[pending] " .. text, "GhReviewPending"
    end
  end
  return text, first.outdated and "GhReviewOutdated" or "GhReviewComment"
end

---@param st gh_review.State
---@param buf integer
local function clear(st, buf)
  pcall(vim.api.nvim_buf_clear_namespace, buf, ns, 0, -1)
  st.drawn[buf] = nil
end

---The panes of a tab: from its last render, else asked from codediff.
---@param tab integer
---@return gh_review.Panes?
local function panes_of(tab)
  if not panes[tab] then
    local view = codediff.view(tab)
    if view then
      panes[tab] = { LEFT = view.LEFT.buf, RIGHT = view.RIGHT.buf, path = view.path }
    end
  end
  return panes[tab]
end

---Draw the comments of a tab's PR into its diff panes.
---@param tab integer
local function render(tab)
  local st = state[tab]
  if not st then
    return
  end
  local p = panes_of(tab) or { path = "" }

  -- buffers the diff no longer shows (file switched, view closed)
  for buf in pairs(st.drawn) do
    if buf ~= p.LEFT and buf ~= p.RIGHT then
      clear(st, buf)
    end
  end

  local sign = config.options.comments.sign
  for _, side in ipairs({ "LEFT", "RIGHT" }) do
    local buf = p[side]
    if buf and vim.api.nvim_buf_is_valid(buf) then
      clear(st, buf)
      local count = vim.api.nvim_buf_line_count(buf)
      for line, list in pairs(p.path ~= "" and st.index[side][p.path] or {}) do
        if line <= count then
          local text, hl = summary(list)
          vim.api.nvim_buf_set_extmark(buf, ns, line - 1, 0, {
            sign_text = sign ~= "" and sign or nil,
            sign_hl_group = hl,
            virt_text = { { "  " .. text, hl } },
            virt_text_pos = "eol",
            hl_mode = "combine",
          })
        end
      end
      st.drawn[buf] = true
    end
  end
end

---Review comments on a file of the PR reviewed in `tab`.
---@param tab integer
---@param path string
---@return gh_review.Count? nil when it has none
function M.count(tab, path)
  return state[tab] and state[tab].counts[path]
end

---Forget a tab's comments and clear them from its buffers.
---@param tab integer
function M.detach(tab)
  local st = state[tab]
  if st then
    for buf in pairs(st.drawn) do
      clear(st, buf)
    end
  end
  state[tab] = nil
  panes[tab] = nil
end

---Detach every tab that is no longer open.
---@param open table<integer, boolean> open tab handles
function M.detach_closed(open)
  for _, tbl in ipairs({ state, panes }) do
    for tab in pairs(tbl) do
      if not open[tab] then
        M.detach(tab)
      end
    end
  end
end

---Show the comments of `item` in `tab`, if that tab still reviews it.
---@param tab integer
---@param item snacks.picker.gh.Item
local function show_item(tab, item)
  local ref = pr.ref(tab)
  if not pr.same(ref, item) then
    return -- the tab moved on (closed, or reviewing something else) meanwhile
  end
  pr.set_status(tab, item)
  if not config.options.comments.enabled then
    return
  end
  state[tab] = {
    ref = ref,
    item = item,
    index = index_comments(item),
    counts = count_comments(item),
    drawn = state[tab] and state[tab].drawn or {},
  }
  render(tab)
  codediff.redraw_explorer(tab)
end

---(Re)load the PR's review comments for a CodeDiff tab.
---@async
---@param tab integer
---@param force? boolean refetch every field from GitHub
function M.load(tab, force)
  local ref = pr.ref(tab)
  if ref then
    show_item(tab, pr.get(ref, force))
  end
end

---snacks.gh refreshed `item` (after one of its actions, or a comment posted
---here): reload the comments and status of every tab reviewing it, with a
---single fetch.
---@param item snacks.picker.gh.Item
function M.on_refresh(item)
  local tabs = {}
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    if pr.same(pr.ref(tab), item) then
      table.insert(tabs, tab)
    end
  end
  if #tabs == 0 then
    return
  end
  -- refresh() marked the item dirty, so this refetches it
  util.run(function()
    local fresh = pr.get({ repo = item.repo, number = item.number })
    for _, tab in ipairs(tabs) do
      show_item(tab, fresh)
    end
  end)
end

---Refetch the comments and viewed files of the current CodeDiff tab.
function M.reload()
  local tab = vim.api.nvim_get_current_tabpage()
  local ref = pr.ref(tab)
  if not ref then
    return util.error("This CodeDiff tab is not reviewing a PR")
  end
  util.run(M.load, tab, true)
  util.run(viewed.load, ref)
end

---Show the full comment thread(s) on the cursor line.
function M.show()
  local pane = comment.pane()
  if not pane then
    return
  end
  local st = state[vim.api.nvim_get_current_tabpage()]
  local list = st and (st.index[pane.side][pane.path] or {})[vim.fn.line(".")]
  if not list then
    return util.info("No review comments on this line")
  end

  local lines = {} ---@type string[]
  for i, c in ipairs(list) do
    if i > 1 then
      vim.list_extend(lines, { "", "---", "" })
    end
    local tags = {}
    if c.pending then
      table.insert(tags, "pending")
    end
    if c.outdated then
      table.insert(tags, "outdated")
    end
    local cm = c.comment
    if cm.startLine and cm.startLine ~= cm.line then
      table.insert(tags, ("lines %d-%d"):format(cm.startLine, cm.line or cm.originalLine))
    end
    local when = cm.created and os.date("%Y-%m-%d %H:%M", cm.created) or ""
    local tag = #tags > 0 and ("  _" .. table.concat(tags, ", ") .. "_") or ""
    table.insert(lines, ("**%s** %s%s"):format(author(c), when, tag))
    table.insert(lines, "")
    vim.list_extend(lines, vim.split(cm.body or "", "\n"))
  end

  Snacks.win({
    text = lines,
    ft = "markdown",
    relative = "cursor",
    row = 1,
    col = 0,
    width = math.min(90, math.floor(vim.o.columns * 0.6)),
    height = math.min(#lines + 1, math.floor(vim.o.lines * 0.5)),
    border = "rounded",
    backdrop = false,
    title = (" %s:%d "):format(pane.path, vim.fn.line(".")),
    wo = { wrap = true, linebreak = true, conceallevel = 2, spell = false },
    bo = { filetype = "markdown", modifiable = false },
    keys = { q = "close", ["<esc>"] = "close" },
  })
end

---Redraw whenever CodeDiff renders a file: it swaps and fills its pane
---buffers asynchronously, and fires `CodeDiffRender` once they are ready.
---@param group integer augroup
function M.setup(group)
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = codediff.events.render,
    desc = "Draw the review comments",
    callback = function(ev)
      local data = ev.data or {}
      local tab = data.tabpage
      if not tab then
        return
      end
      panes[tab] = codediff.render_panes(data)
      render(tab)
    end,
  })
end

return M
