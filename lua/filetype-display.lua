---Replaces the filetype and icon of special buffers with something nicer to read.
local M = {}

---@class FiletypeDisplay
---@field name string|fun(buf: integer): string
---@field icon? string defaults to the mini.icons icon of the filetype
---@field hl? string highlight group of the icon, defaults to the mini.icons one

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

---By exact filetype.
---@type table<string, FiletypeDisplay>
M.filetypes = {
  ["neo-tree"] = { name = "Explorer" },
  ["nvim-pack"] = { name = "Plugins", icon = "󰏖", hl = "MiniIconsAzure" },
  ["nvim-undotree"] = { name = "Undo tree", icon = "󰕌", hl = "MiniIconsCyan" },
  checkhealth = { name = "Health" },
  gitcommit = { name = "Commit message" },
  gitrebase = { name = "Rebase" },
  help = { name = "Help" },
  man = { name = "Manual" },
  mason = { name = "Mason" },
  qf = { name = quickfix_name },
  sidekick_terminal = { name = sidekick_name, icon = "󰚩", hl = "MiniIconsOrange" },
  snacks_input = { name = "Input", icon = "󰏫", hl = "MiniIconsCyan" },
  snacks_notif_history = { name = "Notifications", icon = "󰂚", hl = "MiniIconsYellow" },
}

---By Lua pattern, for plugins with many filetypes. Used if there is no exact match, first match wins.
---@type { [1]: string, [2]: FiletypeDisplay }[]
M.patterns = {
  { "^Neogit", { name = "Neogit" } },
  { "^codediff%-", { name = "Diff", icon = "󰢪", hl = "MiniIconsOrange" } },
  { "^dap%-", { name = "Debugger", icon = "󰃤", hl = "MiniIconsRed" } },
  { "^neo%-tree", { name = "Explorer", icon = "󰉹", hl = "MiniIconsYellow" } },
  { "^snacks_picker", { name = "Picker", icon = "󰍉", hl = "MiniIconsAzure" } },
  { "dashboard", { name = "Dashboard", icon = "󰕮", hl = "MiniIconsAzure" } },
}

---By buftype, if the filetype has no match. Covers buffers without a filetype, such as `:terminal`.
---@type table<string, FiletypeDisplay>
M.buftypes = {
  terminal = { name = terminal_name, icon = "󰆍", hl = "MiniIconsGreen" },
}

---@return FiletypeDisplay?
local function find(buf)
  local filetype = vim.bo[buf].filetype
  if M.filetypes[filetype] then
    return M.filetypes[filetype]
  end
  for _, entry in ipairs(M.patterns) do
    if filetype:find(entry[1]) then
      return entry[2]
    end
  end
  return M.buftypes[vim.bo[buf].buftype]
end

---What to show as the filetype of a buffer. Regular filetypes are returned as they are.
---@return string? name nil if there is nothing to show
---@return string? icon
---@return string? hl highlight group of the icon
function M.get(buf)
  local filetype = vim.bo[buf].filetype
  local display = find(buf) or { name = filetype }

  local name = display.name
  if type(name) == "function" then
    name = name(buf)
  end
  if name == "" then
    return nil
  end

  local icon, hl = display.icon, display.hl
  if not icon or not hl then
    local ok, default_icon, default_hl = pcall(MiniIcons.get, "filetype", filetype)
    if ok then
      icon, hl = icon or default_icon, hl or default_hl
    end
  end
  return name, icon, hl
end

return M
