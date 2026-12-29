vim.schedule(function()
  vim.pack.add({ "https://github.com/neovim/nvim-lspconfig" })

  vim.lsp.enable({ "lua_ls" })
  vim.lsp.enable({ "pyright" })
  vim.lsp.enable({ "ty" })
  vim.lsp.enable({ "clangd" })
  vim.lsp.enable({ "cmake" })
  vim.lsp.enable({ "kotlin_lsp" })
  vim.lsp.enable({ "rust_analyzer" })
  vim.lsp.enable({ "groovy-language-server" })

  vim.lsp.document_color.enable(true, nil, { style = "virtual" })

  -- Cap hover window size (default K mapping calls vim.lsp.buf.hover()).
  -- Some servers (e.g. kotlin_lsp) return long unwrapped lines that otherwise span the whole screen.
  local hover = vim.lsp.buf.hover
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.lsp.buf.hover = function(config)
    return hover(vim.tbl_extend("keep", config or {}, {
      max_width = math.min(100, math.floor(vim.o.columns * 0.6)),
      max_height = math.floor(vim.o.lines * 0.5),
    }))
  end

  require("which-key").add({
    mode = { "n" },

    { "gr", group = "LSP" },

    { "gra", vim.lsp.buf.code_action, desc = "Codeaction" },
    { "grc", "<cmd>Picker lsp_declarations<cr>", desc = "Declarations" },
    { "grd", "<cmd>Picker lsp_definitions<cr>", desc = "Definintions" },
    { "grI", "<cmd>Picker lsp_implementations<cr>", desc = "Implementations" },
    { "grn", vim.lsp.buf.rename, desc = "Rename" },
    { "grr", "<cmd>Picker lsp_references<cr>", desc = "References" },
    { "gri", "<cmd>Picker lsp_incoming_calls<cr>", desc = "Incoming Calls" },
    { "gro", "<cmd>Picker lsp_outgoing_calls<cr>", desc = "Outgoing Calls" },
    { "grt", "<cmd>Picker lsp_type_definitions<cr>", desc = "Type definitions" },
    { "grx", vim.lsp.buf.codelens, desc = "Codelens" },
  })
end)
