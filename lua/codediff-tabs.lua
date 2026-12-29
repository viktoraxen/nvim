---Names the tabs of CodeDiff and reuses a tab that already shows the same diff.
---
---CodeDiff has no public way to do this, so this wraps two of its private functions. Everything that
---depends on its internals is in this file. If they change, CodeDiff still works, but without these extras.
local M = {}

---How long a diff may take to load. After that, its tab is no longer reused.
local LOAD_TIMEOUT_MS = 10000

---What a tab shows, stored in `vim.t.diff_view`. Two equal ones show the same thing.
---@class codediff_tabs.DiffView
---@field panel? string "explorer" or "history"
---@field conflict? boolean
---@field root? string
---@field original? string the revisions, as the user typed them if known
---@field modified? string
---@field original_path? string relative to the root if there is one
---@field modified_path? string
---@field pathspec? string[]
---@field range? string
---@field file? string
---@field base? string
---@field lines? integer[]
---@field reverse? boolean

local function warn(message)
  vim.notify_once(message, vim.log.levels.WARN, { title = "CodeDiff tabs" })
end

local function real_path(path)
  return path and (vim.uv.fs_realpath(path) or path)
end

---The same path as in the public `get_session`.
local function get_path(ref)
  for _, path in ipairs({ ref.relative or "", ref.absolute or "" }) do
    if path ~= "" then
      return path
    end
  end
end

---@param config SessionConfig
---@return codediff_tabs.DiffView
local function describe(config)
  local data = config.panel and config.panel.data or {}
  local source = config.source_revisions or data.source_revisions or {}
  return {
    panel = config.panel and config.panel.name,
    conflict = config.conflict,
    root = real_path(config.git_root),
    original = source.original or config.original_revision,
    modified = source.modified or config.modified_revision,
    original_path = get_path(config.original),
    modified_path = get_path(config.modified),
    pathspec = data.pathspec,
    range = data.range,
    file = data.file_path,
    base = data.base_revision,
    lines = data.line_range,
    reverse = data.reverse,
  }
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

---@param diff codediff_tabs.DiffView
local function name_history(diff)
  local details = {}
  if diff.file then
    local lines = diff.lines and (":%d-%d"):format(diff.lines[1], diff.lines[2]) or ""
    table.insert(details, vim.fs.basename(diff.file) .. lines)
  end
  if diff.range and diff.range ~= "" then
    table.insert(details, diff.range)
  end
  if diff.base then
    table.insert(details, "vs " .. diff.base)
  end
  if diff.reverse then
    table.insert(details, "reversed")
  end
  return join_details("History", details)
end

---@param diff codediff_tabs.DiffView
local function name_revisions(diff)
  local original, modified = diff.original, diff.modified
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

---@param diff codediff_tabs.DiffView
local function name_diff(diff)
  local original_name = vim.fs.basename(diff.original_path or "")
  local modified_name = vim.fs.basename(diff.modified_path or "")

  if diff.panel == "history" then
    return name_history(diff)
  end
  if diff.conflict then
    return "Merge: " .. modified_name
  end
  if not diff.root then
    if original_name == "" or modified_name == "" then
      return "Diff: " .. original_name .. modified_name -- followed a file outside of any repo
    end
    return ("Diff: %s ↔ %s"):format(original_name, modified_name)
  end
  if not diff.panel then
    return ("Diff: %s (%s)"):format(modified_name, name_revisions(diff))
  end

  local details = { name_revisions(diff) }
  vim.list_extend(details, diff.pathspec or {})
  return join_details("Diff", details)
end

---Diffs of another repo or worktree than the one nvim is in also get its name.
---@param diff codediff_tabs.DiffView
local function get_tab_name(diff)
  local name = name_diff(diff)
  local cwd = vim.fn.getcwd() -- empty if the directory was deleted
  local cwd_root = cwd ~= "" and vim.fs.root(cwd, ".git") or nil
  if diff.root and diff.root ~= real_path(cwd_root) then
    return ("%s [%s]"):format(name, vim.fs.basename(diff.root))
  end
  return name
end

---@param diff codediff_tabs.DiffView
local function mark_tab(tab, diff)
  vim.t[tab].diff_view = diff
  vim.t[tab].tab_name = get_tab_name(diff)
  vim.cmd.redrawtabline()
end

local function unmark_tab(tab)
  vim.t[tab].diff_view = nil
  vim.t[tab].diff_loading_since = nil
  vim.t[tab].tab_name = nil
  vim.cmd.redrawtabline()
end

local function is_loading(tab)
  local since = vim.t[tab].diff_loading_since
  return since ~= nil and vim.uv.now() - since < LOAD_TIMEOUT_MS
end

---The tab that already shows `diff`, or is loading it.
---@param diff codediff_tabs.DiffView
---@param config SessionConfig
local function find_tab(diff, config)
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    if vim.deep_equal(vim.t[tab].diff_view, diff) then
      local session = require("codediff").get_session(tab)
      if not session and not is_loading(tab) then
        unmark_tab(tab) -- lost its diff without a CodeDiffClose
      elseif not session or not config.layout or config.layout == session.layout then
        return tab
      end
    end
  end
end

---Refreshes the diff in `tab`, and shows `file` in it.
local function refresh(tab, file)
  local codediff = require("codediff")
  local function select_file()
    if file and vim.api.nvim_tabpage_is_valid(tab) then
      codediff.select_file(file, { tabpage = tab })
    end
  end

  -- The public refresh does not tell when it is done, and `file` may only be listed after that
  local ok, private = pcall(require, "codediff.ui.refresh")
  if ok and type(private.request) == "function" then
    private.request(tab, { full = true }, select_file)
  else
    codediff.refresh(tab)
    select_file()
  end
end

---Switches to an already open diff and updates it, as if it had just been opened.
---@param file? string the file to show
local function reuse_tab(tab, file)
  vim.api.nvim_set_current_tabpage(tab)
  local session = require("codediff").get_session(tab)
  if not session then
    return -- still loading
  end

  refresh(tab, file)
  -- Lets gh-review know which PR the tab shows
  vim.api.nvim_exec_autocmds("User", {
    pattern = "CodeDiffOpen",
    modeline = false,
    data = { tabpage = tab, mode = session.mode },
  })
  vim.cmd.redrawtabline()
end

---Calls `fn`. An error only costs the names or the reuse of tabs, it must not stop a diff from opening.
local function try(fn, ...)
  local ok, result = pcall(fn, ...)
  if ok then
    return result
  end
  warn(tostring(result))
end

---Every CodeDiff view goes through `view.create`: the command, Neogit's diffs and PR reviews.
local function wrap_create(view)
  local create = view.create
  view.create = function(config, filetype, on_ready, ...)
    local diff = try(describe, config)
    -- Callers that wait for the view need a new one, and so do those that exit nvim with it
    if diff and not on_ready and not config.exit_on_close then
      local tab = try(find_tab, diff, config)
      if tab then
        -- In Neogit the file under the cursor was asked for, elsewhere it is just the file being edited
        local from_neogit = vim.bo.filetype:find("^Neogit") ~= nil
        try(reuse_tab, tab, from_neogit and config.panel and config.panel.data.focus_file or nil)
        return
      end
    end

    local result = create(config, filetype, on_ready, ...)
    if diff then
      -- Only single files and merges are still loading at this point
      vim.t.diff_loading_since = not config.panel and vim.uv.now() or nil
      try(mark_tab, vim.api.nvim_get_current_tabpage(), diff)
    end
    return result
  end
end

---Whether the tab shows what a bare :CodeDiff shows, the current changes of a repo.
---@param diff codediff_tabs.DiffView
local function is_current_changes(diff)
  return diff.panel == "explorer" and diff.root ~= nil and diff.original == nil
end

---A bare :CodeDiff closes the diff it is run from. Only do that for the current changes, from any
---other diff it should open or switch to them.
local function wrap_command(commands)
  local run = commands.vscode_diff
  commands.vscode_diff = function(opts, ...)
    local diff = vim.t.diff_view
    if diff and not is_current_changes(diff) and #(opts.fargs or {}) == 0 then
      opts = vim.tbl_extend("force", opts, { fargs = { "--" } })
    end
    return run(opts, ...)
  end
end

---A diff of a single file follows along when another file is opened in it.
local function on_render(tab)
  vim.t[tab].diff_loading_since = nil

  local diff = vim.t[tab].diff_view
  local session = require("codediff").get_session(tab)
  if not diff or diff.panel or not session then
    return
  end

  local updated = vim.tbl_extend("force", diff, {
    root = real_path(session.git_root),
    original_path = session.original.path,
    modified_path = session.modified.path,
  })
  if not vim.deep_equal(updated, diff) then
    mark_tab(tab, updated)
  end
end

---@return table? module nil if it does not have the function
local function get_module(name, fn)
  local ok, module = pcall(require, name)
  if ok and type(module) == "table" and type(module[fn]) == "function" then
    return module
  end
  warn(("%s.%s is gone, probably after an update"):format(name, fn))
end

function M.setup()
  local view = get_module("codediff.ui.view", "create")
  local commands = get_module("codediff.commands", "vscode_diff")
  if not view or not commands or not get_module("codediff", "get_session") then
    return
  end

  wrap_create(view)
  wrap_command(commands)

  local group = vim.api.nvim_create_augroup("codediff_tabs", { clear = true })

  local function on_event(event, desc, callback)
    vim.api.nvim_create_autocmd("User", {
      group = group,
      pattern = event,
      desc = desc,
      callback = function(ev)
        local tab = ev.data and ev.data.tabpage
        if tab and vim.api.nvim_tabpage_is_valid(tab) and vim.t[tab].diff_view then
          try(callback, tab)
        end
      end,
    })
  end

  on_event("CodeDiffRender", "Name the tab after the file that is shown now", on_render)
  on_event("CodeDiffClose", "The tab may outlive its diff", unmark_tab)
end

return M
