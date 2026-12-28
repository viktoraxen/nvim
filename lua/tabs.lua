---Names every tab after what it shows and makes sure the same view is never open in two tabs.
local M = {}

local filetype_display = require("filetype-display")

---Longer names are cut off.
local MAX_NAME_WIDTH = 40

---Tab -> the last focused window that is not a side window.
local main_wins = {}

local function is_split(win)
  return vim.api.nvim_win_get_config(win).relative == ""
end

local function get_filetype(win)
  return vim.bo[vim.api.nvim_win_get_buf(win)].filetype
end

local function is_main_win(win)
  return is_split(win) and not filetype_display.is_side(get_filetype(win))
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

---The name of the view that takes over the tab, if any. Floats come and go, so they never do.
local function get_view_name(tab)
  local best_name, best_rank = nil, 0
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if is_split(win) then
      local name, rank = filetype_display.get_tab_name(get_filetype(win))
      if name and rank > best_rank then
        best_name, best_rank = name, rank
      end
    end
  end
  return best_name
end

---The name of a buffer that is not just a file, such as a help page.
---@return string?
local function get_special_name(buf)
  local name = vim.api.nvim_buf_get_name(buf)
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
  return (filetype_display.get_tab_name(vim.bo[buf].filetype))
end

---@return string name, string? path set if the tab shows a file
local function get_buffer_name(buf)
  local special = get_special_name(buf)
  if special then
    return special
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return "Empty"
  end
  return vim.fs.basename(name), vim.bo[buf].buftype == "" and name or nil
end

---The directory of the project that is open in a tab: its working directory, unless nvim was just
---started from the home or root directory.
---@return string?
local function get_project_dir(tab)
  local dir = vim.fn.getcwd(-1, vim.api.nvim_tabpage_get_number(tab)) -- empty if the directory was deleted
  if dir ~= "" and dir ~= "/" and dir ~= vim.uv.os_homedir() then
    return dir
  end
end

---Whether any window of the tab is for editing files, whichever has focus.
local function has_file_win(tab)
  return vim.iter(vim.api.nvim_tabpage_list_wins(tab)):any(function(win)
    return is_main_win(win) and not get_special_name(vim.api.nvim_win_get_buf(win))
  end)
end

---The name of a tab, and the path of its project or file if that is what it shows.
---A plugin integration can name a tab by setting `vim.t.tab_name`.
---@return string name, string? path
local function get_name(tab)
  local pr = vim.t[tab].gh_review
  if pr then
    return ("PR #%d: Diff"):format(pr.number)
  end
  local name = vim.t[tab].tab_name
  if name then
    return tostring(name)
  end
  local view = get_view_name(tab)
  if view then
    return view
  end
  local project = has_file_win(tab) and get_project_dir(tab)
  if project then
    return vim.fs.basename(project), project
  end
  return get_buffer_name(vim.api.nvim_win_get_buf(get_main_win(tab)))
end

---Like `get_name`, but never throws: Neovim removes a tabline that does.
local function get_safe_name(tab)
  local ok, name, path = pcall(get_name, tab)
  if ok then
    return name, path
  end
  ok, name = pcall(get_buffer_name, vim.api.nvim_win_get_buf(vim.api.nvim_tabpage_get_win(tab)))
  return ok and name or "?"
end

---Adds the closest directory that tells `path` apart from the other paths, which have the same last part.
---@param path string
---@param paths table<string, true>
local function add_directory(path, paths)
  local parts = vim.split(path, "/", { plain = true })
  local function is_unique(depth)
    local suffix = "/" .. table.concat(parts, "/", #parts - depth)
    return not vim.iter(pairs(paths)):any(function(other)
      return other ~= path and vim.endswith("/" .. other, suffix)
    end)
  end

  local depth = 1
  while depth < #parts - 1 and not is_unique(depth) do
    depth = depth + 1
  end
  return parts[#parts - depth] .. (depth > 1 and "/…/" or "/") .. parts[#parts]
end

---Names of all tabs. Different projects or files with the same name also get a directory.
function M.names()
  local tabs = vim.tbl_map(function(tab)
    local name, path = get_safe_name(tab)
    return { name = name, path = path }
  end, vim.api.nvim_list_tabpages())

  local paths = {}
  for _, tab in ipairs(tabs) do
    if tab.path then
      paths[tab.name] = paths[tab.name] or {}
      paths[tab.name][tab.path] = true
    end
  end

  return vim.tbl_map(function(tab)
    if tab.path and vim.tbl_count(paths[tab.name]) > 1 then
      return add_directory(tab.path, paths[tab.name])
    end
    return tab.name
  end, tabs)
end

---@param name string
---@param width integer
local function truncate(name, width)
  if vim.api.nvim_strwidth(name) <= width then
    return name
  end
  local length = vim.fn.strchars(name)
  repeat
    length = length - 1
    name = vim.fn.strcharpart(name, 0, length)
  until length <= 0 or vim.api.nvim_strwidth(name) < width
  return name .. "…"
end

---The tabs around the current one that fit in the tabline.
---@param widths integer[] of the labels
---@param current integer
---@return integer first, integer last
local function get_visible_range(widths, current)
  local available = vim.o.columns
  if vim.iter(widths):fold(0, function(sum, width)
    return sum + width
  end) <= available then
    return 1, #widths
  end

  local first, last = current, current
  local used = widths[current] + 4 -- the arrows
  while true do
    if widths[last + 1] and used + widths[last + 1] <= available then
      last = last + 1
      used = used + widths[last]
    elseif widths[first - 1] and used + widths[first - 1] <= available then
      first = first - 1
      used = used + widths[first]
    else
      return first, last
    end
  end
end

function M.render()
  local current = vim.fn.tabpagenr()
  -- Leaves room for the number and the arrows in a narrow window
  local max_width = math.max(1, math.min(MAX_NAME_WIDTH, vim.o.columns - 12))
  local names, widths = {}, {}
  for i, name in ipairs(M.names()) do
    names[i] = truncate(name, max_width)
    widths[i] = vim.api.nvim_strwidth(("  %d %s  "):format(i, names[i]))
  end

  local first, last = get_visible_range(widths, current)
  local parts = {}
  -- %<nr>T makes the text clickable, the arrows lead to the closest hidden tab
  if first > 1 then
    table.insert(parts, ("%%%dT%%#TabLineNr#‹ "):format(first - 1))
  end
  for i = first, last do
    local sel = i == current and "Sel" or ""
    local name = names[i]:gsub("%%", "%%%%")
    table.insert(parts, ("%%%dT%%#TabLineNr%s#  %d %%#TabLine%s#%s  "):format(i, sel, i, sel, name))
  end
  if last < #names then
    table.insert(parts, ("%%%dT%%#TabLineNr# ›"):format(last + 1))
  end
  return table.concat(parts) .. "%T%#TabLineFill#"
end

---Switches to the tab with this name if there is one, otherwise calls `open`.
function M.focus_or(name, open)
  local tab = vim.iter(vim.api.nvim_list_tabpages()):find(function(tab)
    return get_safe_name(tab) == name
  end)
  if tab then
    vim.api.nvim_set_current_tabpage(tab)
  else
    open()
  end
end

local function is_reusable(buf)
  local buftype = vim.bo[buf].buftype
  return vim.api.nvim_buf_get_name(buf) ~= "" and (buftype == "" or buftype == "help" or buftype == "acwrite")
end

---Whether a plugin decides what the tab is about.
local function is_plugin_tab(tab)
  return vim.t[tab].tab_name ~= nil or vim.t[tab].gh_review ~= nil
end

---Closes a new tab again if another tab already shows its file. Switches to that one, unless the new tab
---was left already, as when several are opened at once.
---@param new_tab integer
---@param previous_buf integer the buffer the tab was opened from
local function merge_duplicate(new_tab, previous_buf)
  if not vim.api.nvim_tabpage_is_valid(new_tab) then
    return
  end
  local wins = vim.tbl_filter(is_split, vim.api.nvim_tabpage_list_wins(new_tab))
  local buf = vim.api.nvim_win_get_buf(wins[1])
  -- Opening the same buffer again is on purpose, e.g. :tab split
  if #wins > 1 or is_plugin_tab(new_tab) or buf == previous_buf or not is_reusable(buf) then
    return
  end

  local tab = vim.iter(vim.api.nvim_list_tabpages()):find(function(tab)
    return tab ~= new_tab and not is_plugin_tab(tab) and vim.api.nvim_win_get_buf(get_main_win(tab)) == buf
  end)
  if not tab then
    return
  end

  if vim.api.nvim_get_current_tabpage() == new_tab then
    local cursor = vim.api.nvim_win_get_cursor(wins[1])
    local win = get_main_win(tab)
    vim.api.nvim_set_current_tabpage(tab)
    vim.api.nvim_set_current_win(win)
    pcall(vim.api.nvim_win_set_cursor, win, cursor)
  end
  vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(new_tab))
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

  vim.api.nvim_create_autocmd({ "FileType", "BufEnter", "BufFilePost", "TermOpen", "DirChanged" }, {
    group = group,
    desc = "Update tab names",
    callback = function()
      vim.cmd.redrawtabline()
    end,
  })
end

return M
