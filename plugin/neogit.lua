vim.schedule(function()
  vim.pack.add({
    "https://github.com/neogitorg/neogit",
    "https://github.com/nvim-lua/plenary.nvim",
    "https://github.com/esmuellert/codediff.nvim",
    "https://github.com/folke/snacks.nvim",
  })

  require("neogit").setup({
    graph_style = "unicode",
    -- Placement and size are set in neogit-floats
    floating = { border = "solid" },
    popup = { kind = "floating" },
    commit_editor = { staged_diff_split_kind = "vsplit" },
    integrations = {
      codediff = true,
      snacks = true,
    },
    diff_viewer = "codediff",
  })

  require("which-key").add({
    mode = { "n" },

    { "<leader>g", group = "Git" },
    { "<leader>gG", ":Neogit<cr>", desc = "Neogit" },
    { "<leader>gP", ":Neogit push<cr>", desc = "Push" },
    { "<leader>gb", ":Neogit branch<cr>", desc = "Branch" },
    {
      "<leader>gc",
      function()
        require("tabs").focus_or("Git: Commit", function()
          vim.cmd("Neogit commit")
        end)
      end,
      desc = "Commit",
    },
    { "<leader>gf", ":Neogit fetch<cr>", desc = "Fetch" },
    { "<leader>gl", ":Neogit log<cr>", desc = "Log" },
    { "<leader>gL", ":Neogit log<cr>", desc = "Log" },
    { "<leader>gm", ":Neogit merge<cr>", desc = "Merge" },
    { "<leader>gp", ":Neogit pull<cr>", desc = "Pull" },
    { "<leader>gr", ":Neogit reset<cr>", desc = "Reset" },
    { "<leader>gs", ":Neogit stash<cr>", desc = "Stash" },
  })

  local hl = require("highlight-utils")

  hl.set({
    NeogitDiffHeader = { fg = hl.fg("Exception"), bold = true },
    NeogitFloatHeader = { bold = true },
    NeogitFloatHeaderHighlight = { fg = hl.fg("Operator"), bold = true },
  })

  local floats = require("neogit-floats")

  hl.set(floats.highlights)
  floats.setup()
end)
