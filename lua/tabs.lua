---Names every tab after what it shows and makes sure the same view is never open in two tabs.
local M = {}

---Views that take over a tab, by filetype. The first match names the tab, whichever window has focus.
local VIEWS = {
  { "gitcommit", "Git: Commit" },
  { "gitrebase", "Git: Rebase" },
  { "NeogitStatus", "Git: Status" },
  { "NeogitLogView", "Git: Log" },
  { "NeogitReflogView", "Git: Reflog" },
  { "NeogitRefsView", "Git: Refs" },
  { "NeogitStashView", "Git: Stashes" },
  { "NeogitCommitSelectView", "Git: Select commit" },
  { "NeogitGitCommandHistory", "Git: Command history" },
  { "nvim-pack", "Plugin updates" },
}

---Side windows never name a tab.
local SIDE_FILETYPES = {
  ["neo-tree"] = true,
  ["nvim-undotree"] = true,
  sidekick_terminal = true,
  qf = true,
}

---Tab -> the last focused window that is not a side window.
local main_wins = {}

local function is_split(win)
  return vim.api.nvim_win_get_config(win).relative == ""
end

local function is_main_win(win)
  return is_split(win) and not SIDE_FILETYPES[vim.bo[vim.api.nvim_win_get_buf(win)].filetype]
end

---The window that a tab is about.
local function get_main_win(tab)
  local current = vim.api.nvim_tabpage_get_win(tab)
  if is_main_win(current) then
    main_wins[tab] = current
    return current
  end

  local last = main_wins[tab]
  if last and vim.api.nvim_win_is_valid(last) and vim.api.nvim_win_get_tabpage(last) == tab and is_main_win(last) then
    return last
  end

  return vim.iter(vim.api.nvim_tabpage_list_wins(tab)):find(is_main_win) or current
end

local function get_view_name(tab)
  local filetypes = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    filetypes[vim.bo[vim.api.nvim_win_get_buf(win)].filetype] = true
  end
  for _, view in ipairs(VIEWS) do
    if filetypes[view[1]] then
      return view[2]
    end
  end
end

---@return string name, string? path set if the tab shows a file
local function get_buffer_name(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  local filetype = vim.bo[buf].filetype
  local buftype = vim.bo[buf].buftype

  local gh_type, gh_number = name:match("^gh://[^/]+/[^/]+/([^/]+)/(%d+)")
  if gh_type then
    return (gh_type == "pr" and "PR #%s: Conversation" or "Issue #%s"):format(gh_number)
  end
  if buftype == "help" then
    return "Help: " .. vim.fn.fnamemodify(name, ":t:r")
  end
  if buftype == "terminal" then
    return "Terminal"
  end
  if filetype:find("dashboard", 1, true) then
    return "Dashboard"
  end
  if name == "" then
    return "Empty"
  end
  return vim.fs.basename(name), buftype == "" and name or nil
end

---The name of a tab, and the path of its file if that is what it shows.
---@return string name, string? path
local function get_name(tab)
  local pr = vim.t[tab].gh_review
  if pr then
    return ("PR #%d: Diff"):format(pr.number)
  end
  local diff = vim.t[tab].diff_view
  if diff then
    return diff.name
  end
  local view = get_view_name(tab)
  if view then
    return view
  end
  return get_buffer_name(vim.api.nvim_win_get_buf(get_main_win(tab)))
end

---Names of all tabs. Files with the same name also get their directory.
function M.names()
  local tabs = vim.iter(vim.api.nvim_list_tabpages()):map(function(tab)
    local name, path = get_name(tab)
    return { name = name, path = path }
  end)
  tabs = tabs:totable()

  local paths = {}
  for _, tab in ipairs(tabs) do
    if tab.path then
      paths[tab.name] = paths[tab.name] or {}
      paths[tab.name][tab.path] = true
    end
  end

  return vim
    .iter(tabs)
    :map(function(tab)
      if tab.path and vim.tbl_count(paths[tab.name]) > 1 then
        return vim.fs.basename(vim.fs.dirname(tab.path)) .. "/" .. tab.name
      end
      return tab.name
    end)
    :totable()
end

function M.render()
  local current = vim.fn.tabpagenr()
  local parts = {}
  for i, name in ipairs(M.names()) do
    local sel = i == current and "Sel" or ""
    -- %<nr>T makes the label clickable
    table.insert(
      parts,
      ("%%%dT%%#TabLineNr%s#  %d %%#TabLine%s#%s  "):format(i, sel, i, sel, (name:gsub("%%", "%%%%")))
    )
  end
  return table.concat(parts) .. "%T%#TabLineFill#"
end

---Switches to the first tab that `matches`.
---@param matches fun(tab: integer): boolean?
---@return integer? tab
local function focus_tab(matches)
  local tab = vim.iter(vim.api.nvim_list_tabpages()):find(matches)
  if tab then
    vim.api.nvim_set_current_tabpage(tab)
  end
  return tab
end

---Switches to the tab with this name if there is one, otherwise calls `open`.
function M.focus_or(name, open)
  if not focus_tab(function(tab)
    return get_name(tab) == name
  end) then
    open()
  end
end

local function shorten_revision(revision)
  local hash, suffix = revision:match("^(%x+)(%^?)$")
  if hash and #hash >= 8 then
    return hash:sub(1, 7) .. suffix
  end
  return revision
end

---What a history or explorer shows besides its default, e.g. a range or a file.
local function join_details(title, details)
  return #details > 0 and title .. ": " .. table.concat(details, ", ") or title
end

---@param config SessionConfig
local function name_history(config)
  local data = config.panel.data
  local details = {}
  if data.file_path then
    local lines = data.line_range and (":%d-%d"):format(data.line_range[1], data.line_range[2]) or ""
    table.insert(details, vim.fs.basename(data.file_path) .. lines)
  end
  if data.range and data.range ~= "" then
    table.insert(details, data.range)
  end
  if data.base_revision then
    table.insert(details, "vs " .. data.base_revision)
  end
  if data.reverse then
    table.insert(details, "reversed")
  end
  return join_details("History", details)
end

---The revisions as the user typed them, if known.
---@param config SessionConfig
local function get_revisions(config)
  local source = config.source_revisions or (config.panel and config.panel.data.source_revisions) or {}
  return source.original or config.original_revision, source.modified or config.modified_revision
end

local function name_revisions(original, modified)
  if not original then
    return "Current"
  end
  if modified == ":0" then
    return original == "HEAD" and "Staged" or "Staged vs " .. shorten_revision(original)
  end
  if not modified or modified == "WORKING" then
    return shorten_revision(original)
  end
  if original == modified .. "^" then
    return "Commit " .. shorten_revision(modified)
  end
  return shorten_revision(original) .. ".." .. shorten_revision(modified)
end

---@param config SessionConfig
local function name_diff(config)
  local original_path = config.original.absolute or config.original.relative or ""
  local modified_path = config.modified.absolute or config.modified.relative or ""
  local original, modified = get_revisions(config)

  if config.panel and config.panel.name == "history" then
    return name_history(config)
  end
  if config.conflict then
    return "Merge: " .. vim.fs.basename(modified_path)
  end
  if not config.git_root then
    return ("Diff: %s ↔ %s"):format(vim.fs.basename(original_path), vim.fs.basename(modified_path))
  end
  if not config.panel then
    return ("Diff: %s (%s)"):format(vim.fs.basename(modified_path), name_revisions(original, modified))
  end

  local details = { name_revisions(original, modified) }
  vim.list_extend(details, config.panel.data.pathspec or {})
  return join_details("Diff", details)
end

local function real_path(path)
  return path and (vim.uv.fs_realpath(path) or path)
end

---Two diffs with the same key show the same thing.
---@param config SessionConfig
local function get_diff_key(config)
  local data = config.panel and config.panel.data or {}
  local original, modified = get_revisions(config)
  return vim.inspect({
    panel = config.panel and config.panel.name,
    conflict = config.conflict,
    root = real_path(config.git_root),
    original = original,
    modified = modified,
    original_path = config.original.absolute or config.original.relative,
    modified_path = config.modified.absolute or config.modified.relative,
    pathspec = data.pathspec,
    range = data.range,
    file = data.file_path,
    base = data.base_revision,
    lines = data.line_range,
    reverse = data.reverse,
  })
end

---Diffs of another repo or worktree than the one nvim is in also get its name.
local function add_repo_name(name, root)
  local cwd_root = vim.fs.root(vim.fn.getcwd(), ".git")
  if root and real_path(root) ~= real_path(cwd_root) then
    return ("%s [%s]"):format(name, vim.fs.basename(root))
  end
  return name
end

---Updates an already open diff, as if it had just been opened.
local function reuse_diff(tab, config, select_file)
  local codediff = require("codediff")
  local session = codediff.get_session(tab)
  if not session then
    return -- still loading
  end

  local file = config.panel and config.panel.data.focus_file
  require("codediff.ui.refresh").request(tab, { full = true }, function()
    if select_file and file and vim.api.nvim_tabpage_is_valid(tab) then
      codediff.select_file(file, { tabpage = tab })
    end
  end)
  -- Lets gh-review know which PR the tab shows
  vim.api.nvim_exec_autocmds("User", {
    pattern = "CodeDiffOpen",
    modeline = false,
    data = { tabpage = tab, mode = session.mode },
  })
end

---Every CodeDiff view goes through `view.create`: the command, Neogit's diffs and PR reviews.
function M.setup_codediff()
  local view = require("codediff.ui.view")
  local commands = require("codediff.commands")

  local create = view.create
  view.create = function(config, filetype, on_ready)
    local key = get_diff_key(config)
    -- In Neogit the file under the cursor was asked for, elsewhere it is just the file being edited
    local select_file = vim.bo.filetype:find("^Neogit") ~= nil

    -- Callers that wait for the view need a new one
    local tab = not on_ready
      and focus_tab(function(tab)
        local diff = vim.t[tab].diff_view
        return diff and diff.key == key
      end)
    if tab then
      reuse_diff(tab, config, select_file)
      return
    end

    local result = create(config, filetype, on_ready)
    vim.t.diff_view = {
      key = key,
      name = add_repo_name(name_diff(config), config.git_root),
      current = config.panel ~= nil and config.panel.name == "explorer" and get_revisions(config) == nil,
    }
    vim.cmd.redrawtabline()
    return result
  end

  -- A bare :CodeDiff closes the diff it is run from. Only do that for the current changes, from any
  -- other diff it should open or switch to them.
  local run = commands.vscode_diff
  commands.vscode_diff = function(opts)
    local diff = vim.t.diff_view
    if #(opts.fargs or {}) == 0 and diff and not diff.current then
      opts = vim.tbl_extend("force", opts, { fargs = { "--" } })
    end
    return run(opts)
  end
end

local function is_reusable(buf)
  local buftype = vim.bo[buf].buftype
  return vim.api.nvim_buf_get_name(buf) ~= "" and (buftype == "" or buftype == "help" or buftype == "acwrite")
end

---Closes a new tab again if another tab already shows its file, and switches to that one.
---@param new_tab integer
---@param previous_buf integer the buffer the tab was opened from
local function merge_duplicate(new_tab, previous_buf)
  if not vim.api.nvim_tabpage_is_valid(new_tab) or vim.api.nvim_get_current_tabpage() ~= new_tab then
    return
  end
  local wins = vim.tbl_filter(is_split, vim.api.nvim_tabpage_list_wins(new_tab))
  local buf = vim.api.nvim_win_get_buf(wins[1])
  -- Opening the same buffer again is on purpose, e.g. :tab split
  if #wins > 1 or vim.t[new_tab].diff_view or buf == previous_buf or not is_reusable(buf) then
    return
  end

  local cursor = vim.api.nvim_win_get_cursor(wins[1])
  local tab = vim.iter(vim.api.nvim_list_tabpages()):find(function(tab)
    return tab ~= new_tab and not vim.t[tab].diff_view and vim.api.nvim_win_get_buf(get_main_win(tab)) == buf
  end)
  if not tab then
    return
  end

  local win = get_main_win(tab)
  vim.api.nvim_set_current_tabpage(tab)
  vim.api.nvim_set_current_win(win)
  vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(new_tab))
  pcall(vim.api.nvim_win_set_cursor, win, cursor)
end

function M.setup()
  -- Always shown: when it comes and goes, terminals are resized by a row and back without their
  -- program noticing, which leaves the Sidekick window with shifted and duplicated rows
  vim.o.showtabline = 2
  vim.o.tabline = "%!v:lua.require('tabs').render()"

  local group = vim.api.nvim_create_augroup("tabs", { clear = true })
  local previous_buf

  vim.api.nvim_create_autocmd("TabLeave", {
    group = group,
    desc = "Remember which buffer a new tab is opened from",
    callback = function()
      previous_buf = vim.api.nvim_get_current_buf()
    end,
  })

  vim.api.nvim_create_autocmd("TabNewEntered", {
    group = group,
    desc = "Reuse a tab that already shows the file",
    callback = function()
      if vim.g.SessionLoad == 1 then
        return
      end
      local tab, from = vim.api.nvim_get_current_tabpage(), previous_buf
      vim.schedule(function()
        merge_duplicate(tab, from)
      end)
    end,
  })

  vim.api.nvim_create_autocmd("SessionLoadPost", {
    group = group,
    desc = "Sessions saved with a hidden tabline would hide it again",
    callback = function()
      vim.o.showtabline = 2
    end,
  })

  vim.api.nvim_create_autocmd("TabClosed", {
    group = group,
    desc = "Forget closed tabs",
    callback = function()
      for tab in pairs(main_wins) do
        if not vim.api.nvim_tabpage_is_valid(tab) then
          main_wins[tab] = nil
        end
      end
    end,
  })

  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "CodeDiffClose",
    desc = "The tab may outlive its diff",
    callback = function(ev)
      local tab = ev.data and ev.data.tabpage
      if tab and vim.api.nvim_tabpage_is_valid(tab) then
        vim.t[tab].diff_view = nil
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "FileType", "BufEnter", "BufFilePost", "TermOpen" }, {
    group = group,
    desc = "Update tab names",
    callback = function()
      vim.cmd.redrawtabline()
    end,
  })
end

return M
