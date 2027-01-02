---Lets a Sidekick agent have one window in each tab.
---Sidekick keeps the window of a terminal in `terminal.win`. With this, that is the window in the
---current tab, so that toggling, focusing and sending never act on a window in another tab.
---
---Sidekick has no public way to do this, so this uses its internal modules. Look here first if
---Sidekick's windows break after an update.
local M = {}

---The windows of each terminal, in any tab.
---@type table<table, integer[]>
local windows = setmetatable({}, { __mode = "k" })

---The open windows of `terminal`, in all tabs.
---@return integer[]
function M.wins(terminal)
  windows[terminal] = vim.tbl_filter(vim.api.nvim_win_is_valid, windows[terminal] or {})
  return windows[terminal]
end

---@return integer?
local function current_win(terminal)
  local tab = vim.api.nvim_get_current_tabpage()
  return vim.iter(M.wins(terminal)):find(function(win)
    return vim.api.nvim_win_get_tabpage(win) == tab
  end)
end

---Must be called before any terminal has a window. Can be called more than once.
function M.setup()
  -- The metatable of all terminals
  local Terminal = require("sidekick.cli.terminal")

  Terminal.__index = function(terminal, key)
    if key == "win" then
      return current_win(terminal)
    end
    return Terminal[key]
  end

  -- `win` is never stored in the terminal itself, so this is called each time it is set
  Terminal.__newindex = function(terminal, key, value)
    if key ~= "win" then
      rawset(terminal, key, value)
    elseif value and not vim.list_contains(M.wins(terminal), value) then
      table.insert(windows[terminal], value)
    end
    -- Nothing to do for nil, since closed windows are ignored. Closing the last window of a tab
    -- changes the current tab, so it isn't known which window this is for.
  end
end

return M
