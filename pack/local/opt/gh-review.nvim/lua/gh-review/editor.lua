-- Inline comment editor.
--
-- A float anchored below the commented line, with blank virtual lines of the
-- same height under that line in both diff panes: the code splits open around
-- the editor instead of it covering the bottom of the screen.
local codediff = require("gh-review.codediff")
local config = require("gh-review.config")
local util = require("gh-review.util")

local M = {}

local ns = vim.api.nvim_create_namespace("gh_review_comment_box")
local drafts = {} ---@type table<string, string[]> unsent comments by location
local close_box ---@type fun()? closes the open editor, keeping its draft

---@class gh_review.EditorOpts
---@field key string identifies the draft
---@field title string
---@field template? string initial text
---@field line integer anchor line in `parent`
---@field submit async fun(body: string): boolean post the comment; false or an error when it was not

--- Last line of `to_win` drawn at or above screen row `row`: the line in the
--- other diff pane that sits beside `row`.
---@param to_win integer
---@param row integer
local function line_beside(to_win, row)
  local info = vim.fn.getwininfo(to_win)[1]
  local best ---@type integer?
  for lnum = info.topline, info.botline do
    local r = vim.fn.screenpos(to_win, lnum, 1).row
    if r == 0 or r > row then
      break
    end
    best = lnum
  end
  return best
end

--- Screen rows taken by the border of a float.
---@param border any
local function border_rows(border)
  if border == nil or border == "none" or border == "" then
    return 0
  elseif border == "shadow" then
    return 1
  elseif type(border) == "table" then
    -- {top-left, top, top-right, right, bottom-right, bottom, bottom-left, left}, repeated when shorter
    local function part(i)
      local p = border[(i - 1) % #border + 1]
      p = type(p) == "table" and p[1] or p
      return p ~= nil and p ~= "" and 1 or 0
    end
    return #border == 0 and 0 or part(2) + part(6)
  end
  return 2
end

--- Close the open editor, if any, keeping its draft.
function M.close()
  if close_box then
    close_box()
  end
end

--- Open the editor below line `opts.line` of the diff pane `parent`.
---@param parent integer diff pane window
---@param opts gh_review.EditorOpts
function M.open(parent, opts)
  M.close()
  local view = codediff.view(vim.api.nvim_win_get_tabpage(parent))
  local buf = vim.api.nvim_win_get_buf(parent)
  local key = opts.key
  local template = opts.template or ""
  local text = drafts[key] or vim.split(template, "\n")
  local anchor = opts.line
  local border = config.options.editor.border
  local brows = border_rows(border)

  -- screen rows of the anchor line (it may wrap), and the line beside it in the other pane
  local width0 = #(vim.api.nvim_buf_get_lines(buf, anchor - 1, anchor, false)[1] or "")
  local first = vim.fn.screenpos(parent, anchor, 1).row
  local last = vim.fn.screenpos(parent, anchor, math.max(width0, 1)).row
  local wrapped = first > 0 and last >= first and last - first or 0

  local pads = { { win = parent, buf = buf, line = anchor } } ---@type {win: integer, buf: integer, line: integer, id?: integer}[]
  for _, w in ipairs({ view and view.LEFT.win, view and view.RIGHT.win }) do
    if w and w ~= parent and vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_buf(w) ~= buf then
      local other = last > 0 and line_beside(w, last)
      if other then
        pads[#pads + 1] = { win = w, buf = vim.api.nvim_win_get_buf(w), line = other }
      end
    end
  end

  ---@param height integer text rows of the editor
  local function pad(height)
    local virt = {}
    for i = 1, height + brows do
      virt[i] = { { "", "" } }
    end
    for _, p in ipairs(pads) do
      if vim.api.nvim_buf_is_valid(p.buf) then
        p.id = vim.api.nvim_buf_set_extmark(p.buf, ns, p.line - 1, 0, { id = p.id, virt_lines = virt })
      end
    end
  end

  local info = vim.fn.getwininfo(parent)[1]
  local min_h = config.options.editor.min_height
  local max_h = math.max(min_h, math.floor(info.height / 2))
  local height = math.min(math.max(#text + 1, min_h), max_h)
  local submitted, busy, closed = false, false, false

  local win ---@type snacks.win
  local augroup = vim.api.nvim_create_augroup("gh_review_comment_box", { clear = true })

  local function cleanup()
    if closed then
      return
    end
    closed = true
    close_box = nil
    pcall(vim.api.nvim_del_augroup_by_id, augroup)
    for _, p in ipairs(pads) do
      if p.id then
        pcall(vim.api.nvim_buf_del_extmark, p.buf, ns, p.id)
      end
    end
    -- keep the draft unless it was posted: a post still running may fail
    if not submitted and win.buf and vim.api.nvim_buf_is_valid(win.buf) then
      local lines = vim.api.nvim_buf_get_lines(win.buf, 0, -1, false)
      local body = table.concat(lines, "\n")
      drafts[key] = (body:find("%S") and body ~= template) and lines or nil
    end
    if vim.api.nvim_win_is_valid(parent) then
      vim.api.nvim_set_current_win(parent)
    end
  end

  -- fit the editor to its content
  local function resize()
    if not win:valid() then
      return
    end
    local rows = vim.api.nvim_win_text_height(win.win, {}).all
    local h = math.min(math.max(rows + 1, min_h), max_h)
    if h ~= height then
      height = h
      win.opts.height = h
      -- not win:update(), which re-applies `bo` and so re-fires FileType
      vim.api.nvim_win_set_config(win.win, { height = h })
      pad(h)
    end
  end

  -- keep the whole editor in view below the anchor line
  local function reveal()
    local top = vim.fn.screenpos(parent, anchor, 1).row
    local wintop = vim.fn.win_screenpos(parent)[1]
    if top == 0 then
      return
    end
    local overflow = (top - wintop + 1 + wrapped) + height + brows - vim.api.nvim_win_get_height(parent)
    if overflow > 0 then
      vim.api.nvim_win_call(parent, function()
        vim.cmd(("normal! %d\5"):format(overflow))
      end)
    end
  end

  pad(height)
  reveal()

  win = Snacks.win({
    relative = "win",
    win = parent,
    bufpos = { anchor - 1, 0 },
    row = 1 + wrapped,
    col = 0,
    width = math.max(20, info.width - info.textoff - 3),
    height = height,
    border = border,
    title = " " .. opts.title .. " ",
    title_pos = "left",
    footer_keys = { "<c-s>", "q" },
    enter = true,
    backdrop = false,
    text = text,
    ft = "markdown",
    bo = { filetype = "markdown", modifiable = true },
    wo = {
      wrap = true,
      linebreak = true,
      spell = false,
      winhighlight = "NormalFloat:Normal,FloatBorder:GhReviewEditorBorder,FloatTitle:GhReviewEditorTitle",
    },
    keys = {
      q = "close",
      submit = {
        "<c-s>",
        function(self)
          if busy then
            return
          end
          local body = table.concat(self:lines(), "\n")
          if not body:find("%S") then
            return util.warn("Comment is empty")
          end
          busy = true
          -- else closing the editor leaves the diff pane in insert mode
          vim.cmd.stopinsert()
          util.run(function()
            local ok, posted = pcall(opts.submit, body)
            busy = false
            -- the editor stays open (or the draft kept) to retry
            if not ok then
              error(posted, 0)
            elseif not posted then
              return
            end
            submitted = true
            drafts[key] = nil
            if not closed and self:valid() then
              self:close()
            end
          end)
        end,
        desc = "Submit",
        mode = { "n", "i" },
      },
    },
    on_close = cleanup,
  })
  local this_close = function()
    win:close()
  end
  close_box = this_close
  -- closes this editor only, not one opened after it
  local function close_this()
    if close_box == this_close then
      this_close()
    end
  end

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = augroup,
    buf = win.buf,
    callback = resize,
  })
  -- hide while the anchor line is scrolled out of view. No `pattern`: it only
  -- matches the first window that scrolled, and the diff panes scroll together
  vim.api.nvim_create_autocmd("WinScrolled", {
    group = augroup,
    callback = function()
      if not win:valid() or not vim.api.nvim_win_is_valid(parent) then
        return
      end
      local i = vim.fn.getwininfo(parent)[1]
      local hide = anchor < i.topline or anchor > i.botline
      if vim.api.nvim_win_get_config(win.win).hide ~= hide then
        vim.api.nvim_win_set_config(win.win, { hide = hide })
      end
    end,
  })
  -- CodeDiff switched file in the pane, or the pane went away
  vim.api.nvim_create_autocmd("BufWinLeave", {
    group = augroup,
    buf = buf,
    callback = function()
      vim.schedule(close_this)
    end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = augroup,
    pattern = tostring(parent),
    callback = function()
      vim.schedule(close_this)
    end,
  })

  vim.api.nvim_win_set_cursor(win.win, { 1, 0 })
  vim.cmd.startinsert()
  resize()
end

return M
