local icons = {
  [vim.diagnostic.severity.HINT] = "󰌶 ",
  [vim.diagnostic.severity.INFO] = "󰋽 ",
  [vim.diagnostic.severity.WARN] = "󰀪 ",
  [vim.diagnostic.severity.ERROR] = "󰅚 ",
}

vim.diagnostic.config({
  underline = true,
  update_in_insert = false,
  virtual_text = false,
  float = {
    header = "",
    prefix = "",
    -- The icon is added here since `prefix` misaligns the lines after the first in multiline messages.
    format = function(diagnostic)
      return icons[diagnostic.severity] .. diagnostic.message:gsub("\n", "\n  ")
    end,
  },
  severity_sort = true,
  signs = { text = icons },
})

-- Keep `signs.text` above so tiny-inline-diagnostic can read the icons, but
-- suppress the built-in signs handler so the signcolumn stays hidden.
vim.diagnostic.handlers.signs = {
  show = function() end,
  hide = function() end,
}

-- Look up `open_float` when pressed: tiny-inline-diagnostic replaces it with one that hides the
-- inline diagnostics while the float is open.
vim.keymap.set("n", "gd", function()
  vim.diagnostic.open_float()
end, { desc = "Line diagnostics" })

local hl = require("highlight-utils")

hl.set({
  DiagnosticDebug = { italic = false, update = true },
  DiagnosticError = { italic = false, update = true },
  DiagnosticHint = { italic = false, update = true },
  DiagnosticInfo = { italic = false, update = true },
  DiagnosticTrace = { italic = false, update = true },
  DiagnosticWarn = { italic = false, update = true },
})

hl.link({
  DiagnosticSignDebug = "DiagnosticDebug",
  DiagnosticSignError = "DiagnosticError",
  DiagnosticSignHint = "DiagnosticHint",
  DiagnosticSignInfo = "DiagnosticInfo",
  DiagnosticSignTrace = "DiagnosticTrace",
  DiagnosticSignWarn = "DiagnosticWarn",
})
