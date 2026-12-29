vim.pack.add({
  "https://github.com/rebelot/kanagawa.nvim",
  "https://github.com/vcraescu/islands-dark.nvim",
})

vim.schedule(function()
  vim.pack.add({
    "https://github.com/folke/tokyonight.nvim",
    "https://github.com/rebelot/kanagawa.nvim",
    "https://github.com/EdenEast/nightfox.nvim",
    "https://github.com/catppuccin/nvim",
    "https://github.com/navarasu/onedark.nvim",
    "https://github.com/sainnhe/gruvbox-material",
    "https://github.com/projekt0n/github-nvim-theme",
    "https://github.com/sainnhe/everforest",
    "https://github.com/Mofiqul/vscode.nvim",
    "https://github.com/olimorris/onedarkpro.nvim",
    "https://github.com/pgdouyon/vim-yin-yang",
    "https://github.com/Aejkatappaja/cendre",
  })
end)

-- Kotlin colors taken from IntelliJ's own Islands Dark scheme
-- (themes/islands/IslandSchemeDark.xml in intellij.platform.resources.jar).
require("islands-dark").setup({
  overrides = function(c)
    return {
      -- Code blocks without the theme's background
      ["@markup.raw.block"] = { fg = c.string },
      -- KOTLIN_NAMED_ARGUMENT: `foo(name = x)`
      ["@lsp.mod.namedArgument.kotlin"] = { fg = "#56C1D6" },
      ["@lsp.typemod.parameter.namedArgument.kotlin"] = { fg = "#56C1D6" },
      -- KOTLIN_LABEL: `return@forEach`, `loop@`
      ["@lsp.type.label.kotlin"] = { fg = "#32B8AF" },
      -- Class/top-level properties are purple in IntelliJ (theme clears @lsp.type.property)
      ["@lsp.type.property.kotlin"] = { link = "@property" },
    }
  end,
})

-- Kotlin highlights for every colorscheme
require("highlight-utils").set({
  -- KOTLIN_MUTABLE_VARIABLE: `var`s are underlined
  KotlinMutableVariable = { underline = true, sp = "#84868C" },
  -- kotlin-lsp marks every `val` and parameter readonly, which many themes color as constants
  ["@lsp.mod.readonly.kotlin"] = {},
})

-- kotlin-lsp has no "mutable" modifier, so underline variables/properties
-- that are NOT readonly, like IntelliJ does for `var`.
-- It doesn't tell `const val` from `val` either, so readonly ones are colored
-- as constants when named in SCREAMING_CASE, like the treesitter query does.
vim.api.nvim_create_autocmd("LspTokenUpdate", {
  desc = "Underline mutable Kotlin variables and color constants",
  callback = function(ev)
    local token = ev.data.token
    if vim.bo[ev.buf].filetype ~= "kotlin" then
      return
    end
    if token.type ~= "variable" and token.type ~= "property" then
      return
    end

    local group
    if not token.modifiers.readonly then
      group = "KotlinMutableVariable"
    else
      local name = vim.api.nvim_buf_get_text(ev.buf, token.line, token.start_col, token.end_line, token.end_col, {})[1]
      group = name:match("^_*[A-Z][A-Z%d_]+$") and "@constant"
    end

    if group then
      vim.lsp.semantic_tokens.highlight_token(token, ev.buf, ev.data.client_id, group)
    end
  end,
})

vim.cmd("colorscheme kanagawa")
