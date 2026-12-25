local M = {}

local filetype_display = require("filetype-display")
local hl = require("highlight-utils")

local mode_map = {
  ["n"] = { "Normal", "StlModeNormal" },
  ["no"] = { "Normal", "StlModeNormal" },
  ["nov"] = { "Normal", "StlModeNormal" },
  ["noV"] = { "Normal", "StlModeNormal" },
  ["no\22"] = { "Normal", "StlModeNormal" },
  ["niI"] = { "Normal", "StlModeNormal" },
  ["niR"] = { "Normal", "StlModeNormal" },
  ["niV"] = { "Normal", "StlModeNormal" },
  ["nt"] = { "Normal", "StlModeNormal" },
  ["ntT"] = { "Normal", "StlModeNormal" },
  ["i"] = { "Insert", "StlModeInsert" },
  ["ic"] = { "Insert", "StlModeInsert" },
  ["ix"] = { "Insert", "StlModeInsert" },
  ["v"] = { "Visual", "StlModeVisual" },
  ["vs"] = { "Visual", "StlModeVisual" },
  ["V"] = { "V-Line", "StlModeVisual" },
  ["Vs"] = { "V-Line", "StlModeVisual" },
  ["\22"] = { "V-BLOCK", "StlModeVisual" },
  ["\22s"] = { "V-BLOCK", "StlModeVisual" },
  ["s"] = { "Select", "StlModeVisual" },
  ["S"] = { "S-Line", "StlModeVisual" },
  ["\19"] = { "S-BLOCK", "StlModeVisual" },
  ["R"] = { "Replace", "StlModeReplace" },
  ["Rc"] = { "Replace", "StlModeReplace" },
  ["Rx"] = { "Replace", "StlModeReplace" },
  ["Rv"] = { "V-Replace", "StlModeReplace" },
  ["Rvc"] = { "V-Replace", "StlModeReplace" },
  ["Rvx"] = { "V-Replace", "StlModeReplace" },
  ["c"] = { "Command", "StlModeCommand" },
  ["cv"] = { "Command", "StlModeCommand" },
  ["ce"] = { "Command", "StlModeCommand" },
  ["r"] = { "Prompt", "StlModeCommand" },
  ["rm"] = { "Prompt", "StlModeCommand" },
  ["r?"] = { "Confirm", "StlModeCommand" },
  ["!"] = { "Shell", "StlModeTerminal" },
  ["t"] = { "Terminal", "StlModeTerminal" },
}

local diag_icons = {
  [vim.diagnostic.severity.ERROR] = "󰅚 ",
  [vim.diagnostic.severity.WARN] = "󰀪 ",
  [vim.diagnostic.severity.INFO] = "󰋽 ",
  [vim.diagnostic.severity.HINT] = "󰌶 ",
}

local diag_hl = {
  [vim.diagnostic.severity.ERROR] = "StlDiagError",
  [vim.diagnostic.severity.WARN] = "StlDiagWarn",
  [vim.diagnostic.severity.INFO] = "StlDiagInfo",
  [vim.diagnostic.severity.HINT] = "StlDiagHint",
}

local _git_branch = nil
local _git_cwd = nil

local function update_git_branch(force)
  local cwd = vim.fn.getcwd()

  if not force and cwd == _git_cwd then
    return
  end

  _git_cwd = cwd

  -- The directory may have been deleted, e.g. with its worktree. vim.system would throw.
  if vim.fn.isdirectory(cwd) == 0 then
    _git_branch = nil
    vim.cmd.redrawstatus()
    return
  end

  vim.system({ "git", "rev-parse", "--abbrev-ref", "HEAD" }, { cwd = cwd, text = true }, function(result)
    vim.schedule(function()
      if cwd ~= _git_cwd then
        return -- the directory changed in the meantime
      end
      if result.code == 0 and result.stdout then
        local branch = vim.trim(result.stdout)
        _git_branch = branch ~= "" and branch or nil
      else
        _git_branch = nil
      end
      vim.cmd.redrawstatus()
    end)
  end)
end

local function pad(width, content, max_width)
  return "%-" .. width .. "." .. (max_width or width) .. "(" .. content .. "%)"
end

local function mode_component()
  local mode = vim.api.nvim_get_mode().mode
  local entry = mode_map[mode] or mode_map[mode:sub(1, 1)] or { "UNKNOWN", "StlModeNormal" }
  return pad(10, "%#" .. entry[2] .. "# " .. entry[1] .. " ")
end

local function diagnostics_component()
  local counts = vim.diagnostic.count(0)
  local parts = {}

  for _, severity in ipairs({
    vim.diagnostic.severity.ERROR,
    vim.diagnostic.severity.WARN,
    vim.diagnostic.severity.INFO,
    vim.diagnostic.severity.HINT,
  }) do
    local count = counts[severity] or 0
    if count > 0 then
      table.insert(parts, "%#" .. diag_hl[severity] .. "#" .. diag_icons[severity] .. " " .. count)
    end
  end

  if #parts == 0 then
    return nil
  end

  return pad(20, table.concat(parts, " "))
end

local function git_component()
  if not _git_branch then
    return nil
  end

  local max_len = 50
  local branch = _git_branch
  if vim.fn.strchars(branch) > max_len then
    branch = vim.fn.strcharpart(branch, 0, max_len - 1) .. "…"
  end
  branch = branch:gsub("%%", "%%%%")
  return pad(10, "%#StlGitBranch#  " .. branch, max_len + 3)
end

local function venv_component()
  local venv = os.getenv("VIRTUAL_ENV")

  if not venv then
    return nil
  end

  local name = vim.fn.fnamemodify(venv, ":t")

  return pad(10, "%#StlVenv# 󰹩 " .. name)
end

local function review_component()
  local gh_review = package.loaded["gh-review"]

  if not gh_review then
    return nil
  end

  local text, group = gh_review.status()

  if not text then
    return nil
  end

  return "%#" .. group .. "#" .. text:gsub("%%", "%%%%")
end

local function filetype_component()
  local name, icon, icon_hl = filetype_display.get(vim.api.nvim_get_current_buf())

  if not name then
    return nil
  end

  local text = "%#StlFiletype#" .. name:gsub("%%", "%%%%")

  if icon then
    return "%#" .. (icon_hl or "StlFiletype") .. "#" .. icon .. "  " .. text
  end

  return text
end

local function position_component()
  local mode = vim.api.nvim_get_mode().mode
  local entry = mode_map[mode] or mode_map[mode:sub(1, 1)] or { "UNKNOWN", "StlModeNormal" }
  local hl_str = "%#" .. entry[2] .. "#"
  return pad(7, hl_str .. "%l:%c") .. pad(4, hl_str .. "%p%%")
end

local function padding(width)
  return pad(width, "")
end

function M.render()
  local components = {
    padding(1),
    mode_component(),
    padding(2),
    diagnostics_component() or "",
    padding(2),
    vim.ui.progress_status(),
    "%=",
    review_component() or "",
    padding(2),
    venv_component() or "",
    padding(2),
    git_component() or "",
    padding(2),
    filetype_component() or "",
    padding(5),
    position_component(),
    padding(1),
  }

  return table.concat(components, "%#StatusLine#")
end

function M.setup()
  -- Applied again when the colorscheme changes, by autocommands.lua
  hl.set({
    StatusLine = { bg = "NONE" },
    StatusLineNC = { bg = "NONE" },

    StlModeNormal = { fg = hl.fg("Function"), bold = true },
    StlModeInsert = { fg = hl.fg("String"), bold = true },
    StlModeVisual = { fg = hl.fg("Keyword"), bold = true },
    StlModeReplace = { fg = hl.fg("DiagnosticError"), bold = true },
    StlModeCommand = { fg = hl.fg("DiagnosticWarn"), bold = true },
    StlModeTerminal = { fg = hl.fg("DiagnosticInfo"), bold = true },

    StlDiagError = { fg = hl.fg("DiagnosticError") },
    StlDiagWarn = { fg = hl.fg("DiagnosticWarn") },
    StlDiagInfo = { fg = hl.fg("DiagnosticInfo") },
    StlDiagHint = { fg = hl.fg("DiagnosticHint") },

    StlGitBranch = { fg = hl.fg("Comment") },
    StlVenv = { fg = hl.fg("Comment") },
    StlFiletype = { fg = hl.fg("Normal") },
    StlPosition = { fg = hl.fg("Comment") },
  })

  local group = vim.api.nvim_create_augroup("statusline", { clear = true })

  vim.api.nvim_create_autocmd({ "BufEnter", "DirChanged" }, {
    group = group,
    desc = "Update git branch for statusline",
    callback = function()
      update_git_branch(false)
    end,
  })

  vim.api.nvim_create_autocmd("FocusGained", {
    group = group,
    desc = "Force-refresh git branch (may have changed externally)",
    callback = function()
      update_git_branch(true)
    end,
  })

  vim.api.nvim_create_autocmd("ModeChanged", {
    group = group,
    desc = "Redraw statusline on mode change",
    callback = function()
      vim.cmd.redrawstatus()
    end,
  })

  vim.o.statusline = "%!v:lua.require('statusline').render()"
end

return M
