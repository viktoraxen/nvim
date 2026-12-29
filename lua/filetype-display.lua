---Everything the UI needs to know about special filetypes: what the statusline and the tabs call
---them, and which of them are side windows or have no winbar.
local M = {}

---@class filetype_display.Entry
---@field name? string|fun(buf: integer): string what the statusline shows instead of the filetype
---@field icon? string defaults to the mini.icons icon of the filetype
---@field hl? string highlight group of the icon, defaults to the mini.icons one
---@field tab? string what the tabs call a tab with this view, whichever window has focus
---@field tab_rank? integer the highest one names the tab, 1 by default. With 0 it has to be the main window.
---@field side? boolean a side window, which never names a tab
---@field winbar? false hides the winbar

---The tool running in a sidekick terminal, e.g. "Claude".
local function sidekick_name(buf)
  local tool = vim.b[buf].sidekick_cli
  local name = type(tool) == "table" and tool.name or "sidekick"
  return name:sub(1, 1):upper() .. name:sub(2)
end

---Includes the number of terminals opened with `:Terminal {id}`.
local function terminal_name(buf)
  local id = vim.tbl_get(vim.b[buf], "snacks_terminal", "env", "id")
  return id and "Terminal " .. id or "Terminal"
end

local function quickfix_name()
  return vim.fn.win_gettype() == "loclist" and "Location list" or "Quickfix"
end

---By exact filetype. Fields that are missing here are taken from `M.patterns`.
---@type table<string, filetype_display.Entry>
M.filetypes = {
  ["neo-tree"] = { name = "Explorer", side = true },
  ["nvim-pack"] = { name = "Plugins", icon = "󰏖", hl = "MiniIconsAzure", tab = "Plugin updates" },
  ["nvim-undotree"] = { name = "Undo tree", icon = "󰕌", hl = "MiniIconsCyan", side = true },
  checkhealth = { name = "Health" },
  -- plugin/neogit.lua finds the open commit by this tab name
  gitcommit = { name = "Commit message", tab = "Git: Commit", tab_rank = 2 },
  gitrebase = { name = "Rebase", tab = "Git: Rebase", tab_rank = 2 },
  help = { name = "Help" },
  man = { name = "Manual" },
  mason = { name = "Mason" },
  NeogitCommitSelectView = { tab = "Git: Select commit" },
  NeogitGitCommandHistory = { tab = "Git: Command history" },
  NeogitLogView = { tab = "Git: Log" },
  NeogitReflogView = { tab = "Git: Reflog" },
  NeogitRefsView = { tab = "Git: Refs" },
  NeogitStashView = { tab = "Git: Stashes" },
  NeogitStatus = { tab = "Git: Status" },
  qf = { name = quickfix_name, side = true },
  sidekick_terminal = { name = sidekick_name, icon = "󰚩", hl = "MiniIconsOrange", side = true },
  snacks_input = { name = "Input", icon = "󰏫", hl = "MiniIconsCyan" },
  snacks_notif_history = { name = "Notifications", icon = "󰂚", hl = "MiniIconsYellow" },
}

---By Lua pattern, for plugins with many filetypes. For each field, the first match that has it wins.
---@type { [1]: string, [2]: filetype_display.Entry }[]
M.patterns = {
  { "^Neogit", { name = "Neogit", winbar = false } },
  { "^codediff%-", { name = "Diff", icon = "󰢪", hl = "MiniIconsOrange" } },
  { "^dap%-", { name = "Debugger", icon = "󰃤", hl = "MiniIconsRed" } },
  { "^neo%-tree", { name = "Explorer", icon = "󰉹", hl = "MiniIconsYellow", winbar = false } },
  { "^snacks_picker", { name = "Picker", icon = "󰍉", hl = "MiniIconsAzure" } },
  { "dashboard", { name = "Dashboard", icon = "󰕮", hl = "MiniIconsAzure", tab = "Dashboard", tab_rank = 0 } },
  -- Prefixes that only hide the winbar
  { "^codediff", { winbar = false } },
  { "^dap", { winbar = false } },
  { "^dashboard", { winbar = false } },
  { "^gitcommit", { winbar = false } },
  { "^help", { winbar = false } },
  { "^nvim%-pack", { winbar = false } },
  { "^pager", { winbar = false } },
  { "^qf", { winbar = false } },
  { "^sidekick", { winbar = false } },
  { "^snacks", { winbar = false } },
  { "^terminal", { winbar = false } },
}

---By buftype, if the filetype has no match. Covers buffers without a filetype, such as `:terminal`.
---@type table<string, filetype_display.Entry>
M.buftypes = {
  terminal = { name = terminal_name, icon = "󰆍", hl = "MiniIconsGreen" },
}

---The entry of a filetype that sets `field`.
---@param filetype string
---@param field string
---@return filetype_display.Entry?
local function find(filetype, field)
  local exact = M.filetypes[filetype]
  if exact and exact[field] ~= nil then
    return exact
  end
  for _, entry in ipairs(M.patterns) do
    if entry[2][field] ~= nil and filetype:find(entry[1]) then
      return entry[2]
    end
  end
end

---@return boolean
function M.is_side(filetype)
  local entry = find(filetype, "side")
  return entry ~= nil and entry.side == true
end

---@return boolean
function M.has_winbar(filetype)
  local entry = find(filetype, "winbar")
  return entry == nil or entry.winbar
end

---@return string? name
---@return integer? rank see filetype_display.Entry.tab_rank
function M.get_tab_name(filetype)
  local entry = find(filetype, "tab")
  if entry then
    return entry.tab, entry.tab_rank or 1
  end
end

---What to show as the filetype of a buffer. Regular filetypes are returned as they are.
---@return string? name nil if there is nothing to show
---@return string? icon
---@return string? hl highlight group of the icon
function M.get(buf)
  local filetype = vim.bo[buf].filetype
  local display = find(filetype, "name") or M.buftypes[vim.bo[buf].buftype] or { name = filetype }

  local name = display.name
  if type(name) == "function" then
    name = name(buf)
  end
  if name == "" then
    return nil
  end

  local icon, hl = display.icon, display.hl
  if not icon or not hl then
    -- MiniIcons is a global of mini.nvim, which may not be loaded yet
    local ok, default_icon, default_hl = pcall(function()
      return MiniIcons.get("filetype", filetype)
    end)
    if ok then
      icon, hl = icon or default_icon, hl or default_hl
    end
  end
  return name, icon, hl
end

return M
