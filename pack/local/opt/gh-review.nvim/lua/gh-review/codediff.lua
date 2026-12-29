-- Everything this plugin needs from codediff.nvim, in one place.
--
-- Its documented public API (`require("codediff")`, v4.2.0+), `:CodeDiff` command
-- and `User CodeDiff*` events are used. The exception is the explorer: codediff
-- has no public way to redraw it, to get the file under the cursor or to filter
-- the files of one view, so its internals are used directly. That is
-- feature-detected: if a codediff update moves them, only the explorer badges,
-- marking files from the explorer and hiding untracked files are lost.
local M = {}

---@class gh_review.DiffView
---@field tab integer
---@field root string? repository root
---@field path string repo-relative path of the file shown, "" when none
---@field LEFT {buf: integer?, win: integer?} old side; empty in the inline layout
---@field RIGHT {buf: integer?, win: integer?} new side

---A repo-relative path, or "" for none: GitHub only knows repo files, and
---codediff falls back to absolute paths for files outside the repository.
---@param path string?
---@return string
local function relative(path)
  if not path or path == "" or path:sub(1, 1) == "/" or path:match("^%a:[/\\]") then
    return ""
  end
  return path
end

---The CodeDiff view of a tab, if it has one.
---@param tab? integer defaults to the current tab
---@return gh_review.DiffView?
function M.view(tab)
  tab = tab or vim.api.nvim_get_current_tabpage()
  local ok, codediff = pcall(require, "codediff")
  if not ok or type(codediff.get_session) ~= "function" then
    return
  end
  local sess = codediff.get_session(tab)
  if not sess then
    return
  end
  local original, modified = sess.original or {}, sess.modified or {}
  local path = relative(modified.path)
  if path == "" then
    path = relative(original.path)
  end
  -- inline: the old side is a hidden scratch buffer, only the new side is real
  local inline = sess.layout == "inline" or original.bufnr == modified.bufnr
  return {
    tab = tab,
    root = sess.git_root,
    path = path,
    LEFT = inline and {} or { buf = original.bufnr, win = original.winid },
    RIGHT = { buf = modified.bufnr, win = modified.winid },
  }
end

---@param tab integer
---@return boolean
function M.is_diff_tab(tab)
  return M.view(tab) ~= nil
end

---Diff side shown in `win`, if it is a diff pane of `view`.
---@param view gh_review.DiffView
---@param win integer
---@return "LEFT"|"RIGHT"?
function M.side_of(view, win)
  if view.RIGHT.win == win then
    return "RIGHT"
  elseif view.LEFT.win == win then
    return "LEFT"
  end
end

---Panes of a `User CodeDiffRender` event: {LEFT = buf?, RIGHT = buf, path}.
---@param data table event data
---@return {LEFT?: integer, RIGHT?: integer, path: string}
function M.render_panes(data)
  local inline = data.layout == "inline" or data.original_bufnr == data.modified_bufnr
  return {
    LEFT = not inline and data.original_bufnr or nil,
    RIGHT = data.modified_bufnr,
    path = relative(data.path),
  }
end

---@param status? {unstaged: {status: string}[]?} files of an explorer
local function remove_untracked(status)
  if status and status.unstaged then
    status.unstaged = vim.tbl_filter(function(file)
      return file.status ~= "??"
    end, status.unstaged)
  end
end

---Make codediff leave untracked files out of the explorers that review a PR:
---those marked with `gh_review` in their panel data, which codediff keeps when
---it refreshes. Its `explorer.untracked` option would affect every view.
---@param is_review fun(root: string?): boolean is the explorer being opened a review?
local function hide_untracked(is_review)
  local view_ok, view = pcall(require, "codediff.ui.view")
  local panel_ok, panel = pcall(require, "codediff.ui.refresh.panel")
  if not view_ok or not panel_ok or type(view.create) ~= "function" or type(panel.read) ~= "function" then
    return
  end
  if view._gh_review then -- wrap once
    return
  end
  view._gh_review = true

  local create = view.create
  view.create = function(config, ...)
    local p = config.panel
    if p and p.name == "explorer" and p.data and is_review(config.git_root) then
      p.data.gh_review = true
      remove_untracked(p.data.status_result)
    end
    return create(config, ...)
  end

  local read = panel.read
  panel.read = function(session, done)
    return read(session, function(err, data)
      if data and session.panel.data.gh_review then
        data.gh_review = true -- may have been marked while reading
        remove_untracked(data.status_result)
      end
      done(err, data)
    end)
  end
end

---Hide untracked files in the explorer of a tab from its next refresh on, for a
---review that reuses a view that was already open.
---@param tab integer
function M.mark_review(tab)
  local ok, lifecycle = pcall(require, "codediff.ui.lifecycle")
  local sess = ok and type(lifecycle.get_session) == "function" and lifecycle.get_session(tab)
  if sess and sess.panel and sess.panel.data then
    sess.panel.data.gh_review = true
  end
end

---Open the explorer diff of the working tree of `root` against the merge
---base of `base`, without untracked files: they are not part of the PR.
---@param root string repository root
---@param base string revision
---@param is_review fun(root: string?): boolean is the explorer being opened this one?
---@return boolean ok, string? err
function M.open_merge_base(root, base, is_review)
  hide_untracked(is_review)
  local ok, err = pcall(vim.cmd, { cmd = "CodeDiff", args = { "--repo", root, base .. "..." } })
  return ok, not ok and tostring(err) or nil
end

---The explorer of a tab, if it has one (internal to codediff).
---@param tab integer
---@return {tree: table, winid: integer?}?
local function explorer(tab)
  local ok, codediff = pcall(require, "codediff")
  local sess = ok and type(codediff.get_session) == "function" and codediff.get_session(tab)
  if not sess or sess.mode ~= "explorer" then
    return
  end
  local lifecycle_ok, lifecycle = pcall(require, "codediff.ui.lifecycle")
  if not lifecycle_ok or type(lifecycle.get_panel_view) ~= "function" then
    return
  end
  local view = lifecycle.get_panel_view(tab)
  local tree = view and view.tree
  if tree and type(tree.render) == "function" and type(tree.get_node) == "function" then
    return view
  end
end

---Is the current window the explorer of the current tab?
---@return boolean
function M.in_explorer()
  local ok, codediff = pcall(require, "codediff")
  local sess = ok and type(codediff.get_session) == "function" and codediff.get_session()
  return sess and sess.explorer ~= nil and sess.explorer.winid == vim.api.nvim_get_current_win() or false
end

---Repo-relative path of the file under the cursor in the explorer.
---@return string? path nil on a directory or heading
function M.explorer_file()
  local view = explorer(vim.api.nvim_get_current_tabpage())
  local node = view and view.tree:get_node()
  local data = node and node.data
  if data and not data.type then
    return relative(data.path)
  end
end

---@alias gh_review.Badges fun(tab: integer, path: string): {text: string, hl: string}[]

local badges ---@type gh_review.Badges?
local rendering ---@type integer? tab whose explorer is being rendered
local formatter ---@type function? our file formatter

---Show segments before the status of the files in the explorer. Drawn by
---`redraw_explorer`, and from then on whenever codediff renders that explorer.
---@param fn gh_review.Badges
function M.set_badges(fn)
  badges = fn
end

---Wrap the explorer's file formatter (`:h codediff-explorer-line-formatters`),
---keeping the one the user configured.
---@return boolean ok
local function wrap_formatter()
  local ok, config = pcall(require, "codediff.config")
  local options = ok and config.options and config.options.explorer
  if not options then
    return false
  end
  options.formatters = options.formatters or {}
  local wrapped = options.formatters.file
  if formatter and wrapped == formatter then
    return true
  end
  if not wrapped then
    local found, defaults = pcall(require, "codediff.ui.explorer.formatters")
    wrapped = found and defaults.file
    if not wrapped then
      return false
    end
  end
  formatter = function(ctx)
    local layout = wrapped(ctx)
    local segments = badges and rendering and badges(rendering, ctx.path) or {}
    if #segments > 0 then
      layout.right = layout.right or {}
      -- the last region is the file status
      table.insert(layout.right, math.max(#layout.right, 1), { segments = segments })
    end
    return layout
  end
  options.formatters.file = formatter
  return true
end

---Redraw the explorer of a tab with up-to-date badges.
---@param tab integer
function M.redraw_explorer(tab)
  local view = badges and explorer(tab)
  if not view or not wrap_formatter() then
    return
  end
  local tree = view.tree
  -- formatters are not told which explorer they format for
  if not tree._gh_review then
    tree._gh_review = true
    local render = tree.render
    tree.render = function(...)
      rendering = tab
      local ok, err = pcall(render, ...)
      rendering = nil
      if not ok then
        error(err, 0)
      end
    end
  end
  tree:render()
end

-- Documented in codediff's `:h codediff-events`, all with `data.tabpage`
M.events = {
  open = "CodeDiffOpen", -- {tabpage, mode}
  close = "CodeDiffClose", -- {tabpage, mode}
  render = "CodeDiffRender", -- {tabpage, path, original_bufnr, modified_bufnr, layout}
}

---Health of every touchpoint: {ok, msg}.
---@return {ok: boolean, msg: string}[]
function M.check()
  local ok, codediff = pcall(require, "codediff")
  local version_ok, version = pcall(require, "codediff.version")
  local lifecycle_ok, lifecycle = pcall(require, "codediff.ui.lifecycle")
  local view_ok, view = pcall(require, "codediff.ui.view")
  local panel_ok, panel = pcall(require, "codediff.ui.refresh.panel")
  local tree_ok, tree = pcall(require, "codediff.ui.lib.tree")
  local formatters_ok, formatters = pcall(require, "codediff.ui.explorer.formatters")
  local v = version_ok and type(version) == "table" and version.VERSION or nil
  return {
    {
      ok = ok and type(codediff.get_session) == "function",
      msg = "require('codediff').get_session (codediff >= 4.2.0)",
    },
    {
      ok = vim.fn.exists(":CodeDiff") == 2,
      msg = ":CodeDiff command" .. (v and (" (codediff " .. tostring(v) .. ")") or ""),
    },
    {
      ok = lifecycle_ok and type(lifecycle.get_panel_view) == "function",
      msg = "codediff.ui.lifecycle.get_panel_view (explorer badges)",
    },
    {
      ok = tree_ok and type(tree.render) == "function" and type(tree.get_node) == "function",
      msg = "codediff.ui.lib.tree render and get_node (explorer badges)",
    },
    {
      ok = formatters_ok and type(formatters.file) == "function",
      msg = "codediff.ui.explorer.formatters.file (explorer badges)",
    },
    {
      ok = view_ok and type(view.create) == "function" and panel_ok and type(panel.read) == "function",
      msg = "codediff.ui.view.create and codediff.ui.refresh.panel.read (hiding untracked files)",
    },
  }
end

return M
