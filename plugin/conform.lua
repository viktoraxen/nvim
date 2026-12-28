vim.schedule(function()
  vim.pack.add({ "https://github.com/stevearc/conform.nvim" })

  require("conform").setup({
    format_on_save = { timeout_ms = 3000, lsp_fallback = true },
    formatters_by_ft = {
      lua = { "stylua" },
      python = { "ruff_fix", "ruff_organize_imports", "ruff_format" },
      c = { "clang_format" },
      cpp = { "clang_format" },
      json = { "prettier" },
      jsonc = { "prettier" },
      kotlin = { "ktlint" },
      rust = { "rustfmt" },
    },
    formatters = {
      ruff_format = { append_args = { "--line-length", "100" } },
      stylua = { prepend_args = { "--indent-width", "2", "--indent-type", "spaces" } },
      ktlint = {
        -- Exits with 1 if some violations can't be corrected, but still formats the rest
        exit_codes = { 0, 1 },
        append_args = {
          "--editorconfig=" .. vim.fn.expand("~/.config/ktlint/.editorconfig"),
          "--stdin-path",
          "$FILENAME",
        },
      },
      clang_format = {
        prepend_args = { "--style=file:" .. vim.fn.expand("~/.clang-format") },
      },
    },
  })
end)
