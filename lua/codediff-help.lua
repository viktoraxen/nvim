---Adds sections to the help window of CodeDiff (g?), which only lists CodeDiff's own keys.
---
---CodeDiff has no public way to do this, so this relies on the filetype and layout of that window. If
---they change, the sections are missing or don't line up, but the rest of the help still works.
local M = {}

-- As wide as in the help window, so that the keys line up
local KEY_COLUMN = 14

local ns = vim.api.nvim_create_namespace("codediff_help_sections")

---@class codediff_help.Section
---@field title string
---@field keys { [1]: string, desc: string }[]
---@field enabled? fun(): boolean whether to show it in the current tab

local sections = {} ---@type codediff_help.Section[]

---@param buf integer
---@param section codediff_help.Section
local function append(buf, section)
  local lines, marks = { "", (" "):rep(KEY_COLUMN + 1) .. section.title }, {}
  table.insert(marks, { 1, 0, #lines[2], "CodeDiffHelpSection" })
  for _, key in ipairs(section.keys) do
    local lhs = ("%" .. KEY_COLUMN .. "s"):format(key[1])
    table.insert(lines, lhs .. " → " .. key.desc)
    table.insert(marks, { #lines - 1, 0, #lhs, "CodeDiffHelpKey" })
    table.insert(marks, { #lines - 1, #lhs, #lhs + #" → ", "CodeDiffHelpSep" })
    table.insert(marks, { #lines - 1, #lhs + #" → ", #lines[#lines], "CodeDiffHelpDesc" })
  end

  local first = vim.api.nvim_buf_line_count(buf)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, -1, -1, false, lines)
  vim.bo[buf].modifiable = false
  for _, mark in ipairs(marks) do
    local row = first + mark[1]
    vim.api.nvim_buf_set_extmark(buf, ns, row, mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
end

---Fits the window to its lines. What doesn't fit on the screen can be scrolled to.
local function resize(win, buf)
  local config = vim.api.nvim_win_get_config(win)
  local width = config.width
  for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    width = math.max(width, vim.fn.strdisplaywidth(line) + 1)
  end
  width = math.min(width, vim.o.columns - 4)
  local height = math.min(vim.api.nvim_buf_line_count(buf), vim.o.lines - 4)
  vim.api.nvim_win_set_config(win, {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
  })
end

---@param section codediff_help.Section
function M.add(section)
  table.insert(sections, section)
end

function M.setup()
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("codediff_help", { clear = true }),
    pattern = "codediff-help",
    desc = "Add sections to the help window of CodeDiff",
    -- Scheduled, since the filetype is set before the window is opened
    callback = vim.schedule_wrap(function(ev)
      local win = vim.fn.win_findbuf(ev.buf)[1]
      if not win then
        return
      end
      for _, section in ipairs(sections) do
        if not section.enabled or section.enabled() then
          append(ev.buf, section)
        end
      end
      resize(win, ev.buf)
    end),
  })
end

return M
