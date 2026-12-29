---Describes the keys of Neogit's views in which-key (<leader><bs>), and adds g? to list only its actions,
---without the keys for moving, scrolling, folding and closing.
---Neogit sets them without descriptions, so which-key left them blank or showed what the key does in
---other buffers.
---
---The names come from Neogit's own mapping config, so remapped keys are described too.
local M = {}

---What the actions of the status view do in views that list commits
local COMMIT_ACTIONS = {
  GoToFile = "Open commit",
  PeekFile = "Peek commit",
  OpenOrScrollDown = "Peek commit or scroll it down",
  OpenOrScrollUp = "Peek commit or scroll it up",
  PeekDown = "Next commit",
  PeekUp = "Previous commit",
}

---Actions that g? leaves out
local NAVIGATION = {
  Close = true,
  CloseFold = true,
  Depth1 = true,
  Depth2 = true,
  Depth3 = true,
  Depth4 = true,
  GoToNextHunkHeader = true,
  GoToPreviousHunkHeader = true,
  MoveDown = true,
  MoveUp = true,
  NextSection = true,
  OpenFold = true,
  OpenOrScrollDown = true,
  OpenOrScrollUp = true,
  PeekDown = true,
  PeekUp = true,
  PreviousSection = true,
  Toggle = true,
}

---@class neogit_keys.View
---@field sections string[] sections of Neogit's mapping config, the first one with the key is used
---@field actions? table<string, string> descriptions of actions, instead of their name
---@field groups? table<string, boolean> whether an action opens a popup, if its name doesn't tell
---@field keys? table<string, string> descriptions of keys that are hardcoded in Neogit
---@field navigation_keys? table<string, string> the same, for keys that g? leaves out

---@class neogit_keys.Key
---@field desc string
---@field group? boolean it opens a popup with more keys
---@field navigation? boolean

---@type table<string, neogit_keys.View>
local views = {
  NeogitStatus = {
    sections = { "popup", "status" },
    navigation_keys = { V = "Select lines" },
  },
  NeogitLogView = {
    sections = { "commit_view", "popup", "status" },
    actions = COMMIT_ACTIONS,
    keys = { ["+"] = "Load more commits" },
    navigation_keys = { ["<tab>"] = "Toggle details" },
  },
  NeogitReflogView = {
    sections = { "commit_view", "popup", "status" },
    actions = COMMIT_ACTIONS,
  },
  NeogitCommitView = {
    sections = { "commit_view", "popup", "status" },
    actions = { YankSelected = "Yank" },
    groups = { YankSelected = true },
  },
  NeogitRefsView = {
    sections = { "refs_view", "popup", "status" },
    actions = COMMIT_ACTIONS,
  },
  NeogitStashView = {
    sections = { "popup", "status" },
    actions = vim.tbl_extend("force", COMMIT_ACTIONS, { CherryPickPopup = "Pop stash", Discard = "Drop stash" }),
    groups = { CherryPickPopup = false },
    navigation_keys = { V = "Select lines" },
  },
  NeogitCommitSelectView = {
    sections = { "status" },
    -- <tab> does nothing there
    keys = { ["<cr>"] = "Select commit" },
    navigation_keys = { ["<tab>"] = "which_key_ignore" },
  },
  NeogitGitCommandHistory = {
    sections = { "status" },
    navigation_keys = { ["<c-j>"] = "Next command", ["<c-k>"] = "Previous command", ["<tab>"] = "Toggle output" },
  },
}

---"CherryPickPopup" -> "Cherry pick"
---@param action string
---@return string
local function humanize(action)
  local words = action:gsub("Popup$", ""):gsub("(%l)([%u%d])", "%1 %2"):lower()
  return (words:gsub("^%l", string.upper))
end

---@param view neogit_keys.View
---@return table<string, neogit_keys.Key> by raw key
local function known_keys(view)
  local mappings = require("neogit.config").values.mappings
  local result = { [vim.keycode("<esc>")] = { desc = "Close", navigation = true } }

  for section in vim.iter(view.sections):rev() do
    for key, action in pairs(mappings[section]) do
      -- Disabled keys are false, and custom ones can be functions
      if type(action) == "string" then
        local group = view.groups and view.groups[action]
        if group == nil then
          group = vim.endswith(action, "Popup")
        end
        result[vim.keycode(key)] = {
          desc = view.actions and view.actions[action] or humanize(action),
          group = group,
          navigation = NAVIGATION[action],
        }
      end
    end
  end
  for key, desc in pairs(view.keys or {}) do
    result[vim.keycode(key)] = { desc = desc }
  end
  for key, desc in pairs(view.navigation_keys or {}) do
    result[vim.keycode(key)] = { desc = desc, navigation = true }
  end

  return result
end

---The only keys which-key may show, while g? is open
---@type { buf: integer, keys: table<string, true> }?
local shown

---For the `filter` option of which-key
---@param mapping wk.Mapping
---@return boolean
function M.filter(mapping)
  if not shown then
    return true
  end
  local raw = vim.keycode(mapping.lhs)
  if mapping.buffer == shown.buf then
    return shown.keys[raw] or false
  end
  -- The names of groups that the keys are in, like g
  return mapping.group ~= nil
    and vim.iter(shown.keys):any(function(key)
      return key ~= raw and vim.startswith(key, raw)
    end)
end

---@param buf integer
---@param keys table<string, true>
local function show(buf, keys)
  local which_key = require("which-key")

  -- Fit the window to the keys. There is no public way to do that for a single window.
  local height = require("which-key.config").win.height
  local min_height = height.min

  shown = { buf = buf, keys = keys }
  height.min = nil
  -- Returns when the window is closed
  local ok, err = pcall(which_key.show, { global = false, expand = false })
  height.min = min_height
  shown = nil
  -- Makes which-key load the keys that were filtered out
  which_key.add({})

  if not ok then
    error(err, 0)
  end
end

---@param buf integer
---@param view neogit_keys.View
local function describe(buf, view)
  local known = known_keys(view)
  local spec = { buffer = buf }

  for _, mode in ipairs({ "n", "x" }) do
    local actions = {} ---@type table<string, true>
    for _, keymap in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
      local raw = vim.keycode(keymap.lhs)
      local key = known[raw]
      if key and not keymap.desc then
        table.insert(spec, {
          keymap.lhs,
          desc = key.desc,
          mode = mode,
          -- Shown as a group, even though which-key doesn't know the keys in it
          expand = key.group and function()
            return {}
          end or nil,
        })
        if not key.navigation then
          actions[raw] = true
        end
      end
    end

    if next(actions) then
      vim.keymap.set(mode, "g?", function()
        show(buf, actions)
      end, { buffer = buf, desc = "Show Neogit's actions" })
    end
  end

  -- Not `desc` on the keymaps, since which-key prefers the descriptions of global keys added to it
  require("which-key").add(spec)
end

function M.setup()
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("neogit_keys", { clear = true }),
    pattern = vim.tbl_keys(views),
    desc = "Describe the keys of Neogit in which-key",
    callback = function(ev)
      describe(ev.buf, views[ev.match])
    end,
  })
end

return M
