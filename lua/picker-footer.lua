---Lists the special keys of a picker in the border below it.
local M = {}

---What the footer calls an action. Others go by the `desc` of their key, or their name.
local labels = {
  bufdelete = "delete",
  gh_actions = "actions",
  gh_browse = "browser",
  gh_codediff_review = "review",
  gh_comment = "comment",
  gh_yank = "copy url",
  git_branch_add = "add",
  git_branch_del = "delete",
  git_restore = "restore",
  git_stage = "stage",
  mark_delete = "delete",
  picker_explorer = "explorer",
  picker_files = "files",
  picker_grep = "grep",
  picker_recent = "recent",
  project_cd = "cd",
  project_files = "files",
  project_open = "open",
  project_open_tab = "new tab",
  scratch_delete = "delete",
  scratch_new = "new",
  tcd = "cd",
  toggle_buffer = "buffer keymaps",
  toggle_global = "global keymaps",
  yank_add = "copy added",
  yank_del = "copy removed",
}

---Keys that are left out, by source. They still work.
local hidden_keys = {
  -- These switch to another picker
  projects = { "<C-F>", "<C-G>", "<C-R>" },
}

---@param keys { key: string, label: string }[]
---@return [string, string][] footer
function M.build(keys)
  local footer = {}
  for _, key in ipairs(keys) do
    local lhs = key.key:lower():gsub("^<m%-", "<a-") -- snacks turns <a-…> into <m-…>
    table.insert(footer, { " " .. lhs .. " ", "SnacksFooterKey" })
    table.insert(footer, { key.label .. " ", "SnacksPickerComment" })
  end
  return footer
end

---@param spec table|string|function a key of a snacks window
---@return string?
local function get_label(spec)
  local action, desc = spec, nil
  if type(spec) == "table" then
    action, desc = spec[1], spec.desc
  end
  if type(action) == "table" then
    action = action[#action] -- runs them all, the last one says what it is for
  end

  local label = labels[action] or desc
  return label or type(action) == "string" and action:gsub("_", " ") or nil
end

---The keys that a source has besides those of every picker.
---@param source string
---@param config snacks.picker.Config
local function special_keys(source, config)
  local found = {}
  -- The keys of the list are left out: they are the same actions, on keys that can't be typed in the input
  for _, win in ipairs({ "input", "preview" }) do
    for key, spec in pairs(vim.tbl_get(config, "win", win, "keys") or {}) do
      local label = spec and get_label(spec)
      local hidden = key == "<CR>" or vim.list_contains(hidden_keys[source] or {}, key)
      if label and not hidden then
        table.insert(found, { key = key, label = win == "preview" and label .. " (in preview)" or label })
      end
    end
  end
  table.sort(found, function(a, b)
    return a.key:lower() < b.key:lower()
  end)

  local confirm = labels[config.confirm]
  if confirm then
    table.insert(found, 1, { key = "<CR>", label = confirm })
  end
  return found
end

---@param opts snacks.picker.Config
---@return boolean
local function has_preview(opts)
  local layout = opts.layout
  -- A preset can refer to another one
  for _ = 1, 5 do
    if type(layout) == "function" then
      layout = layout(opts.source)
    end
    if type(layout) == "string" then
      layout = { preset = layout }
    end
    if type(layout) ~= "table" then
      return true
    end
    if layout.preview ~= nil then
      return layout.preview ~= false
    end
    if vim.list_contains(layout.hidden or {}, "preview") then
      return false
    end
    local preset = layout.preset
    if type(preset) == "function" then
      preset = preset(opts.source)
    end
    layout = type(preset) == "string" and vim.tbl_get(opts, "layouts", preset) or preset
  end
  return true
end

---Adds the footer to the options of a picker. For the `config` option of snacks' picker.
---@param opts snacks.picker.Config
function M.add(opts)
  local config = opts.source and vim.tbl_get(opts, "sources", opts.source)
  if not config then
    return
  end
  local keys = special_keys(opts.source, config)
  if #keys == 0 then
    return
  end

  local name = has_preview(opts) and "preview" or "input"
  opts.win[name] = vim.tbl_extend("keep", opts.win[name] or {}, { footer = M.build(keys) })
end

return M
