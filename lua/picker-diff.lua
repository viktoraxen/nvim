---Makes the diffs in Snacks' previews look more like plain `git diff`: hunk headers show the affected
---lines, and changed lines are red or green without a background.
---
---Snacks has no option for this, so this replaces two functions of an undocumented module. Look here
---first if diff previews break after an update.
local M = {}

---@param index integer
---@param fallback string Highlight group to use if the colorscheme doesn't set terminal colors
local function ansi(index, fallback)
  return function()
    return vim.g["terminal_color_" .. index] or require("highlight-utils").fg(fallback)()
  end
end

---`@@ -10,7 +10,9 @@ context` with an empty line below it, without Snacks' border.
local function format_hunk_header(parse)
  local versions = parse.versions
  local ranges = {}
  for i, version in ipairs(versions) do
    local sign = i == #versions and "+" or "-"
    table.insert(ranges, ("%s%d,%d"):format(sign, version.line, version.count))
  end
  local marker = ("@"):rep(#versions)
  local header = {
    { ("%s %s %s "):format(marker, table.concat(ranges, " "), marker), "SnacksDiffHunkRange" },
    { parse.context_text, "SnacksDiffHunkContext" },
  }
  -- The file header already ends with an empty line
  return parse.is_first and { header, {} } or { {}, header, {} }
end

function M.setup()
  local diff = require("snacks.picker.util.diff")
  if diff.format_hunk_header == format_hunk_header then
    return
  end
  diff.format_hunk_header = format_hunk_header

  local parse_hunk = diff.parse_hunk
  diff.parse_hunk = function(ctx)
    local parse = parse_hunk(ctx)
    parse.is_first = ctx.hunk == ctx.block.hunks[1]
    parse.context_text = ctx.hunk.context or ""
    for i, prefix in ipairs(parse.prefixes) do
      if prefix:find("[-+]") then
        parse.text[i] = { { parse.lines[i] } } -- without syntax highlighting, which would hide the red or green
      end
    end
    return parse
  end
end

function M.set_highlights()
  local hl = require("highlight-utils")
  local red, green, yellow = ansi(1, "Removed"), ansi(2, "Added"), ansi(3, "DiagnosticWarn")
  hl.set({
    SnacksDiffAdd = { fg = green },
    SnacksDiffAddLineNr = { fg = green },
    SnacksDiffDelete = { fg = red },
    SnacksDiffDeleteLineNr = { fg = red },
    SnacksDiffConflict = { fg = yellow },
    SnacksDiffConflictLineNr = { fg = yellow },
    SnacksDiffContext = { fg = hl.fg("Normal") },
    SnacksDiffContextLineNr = { fg = ansi(8, "Comment") },
    SnacksDiffHunkRange = { fg = ansi(6, "Special") },
    SnacksDiffHunkContext = { fg = ansi(8, "Comment") }, -- dimmed, as it isn't part of the hunk's code
  })
end

return M
