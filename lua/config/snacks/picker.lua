local layouts = require("config.snacks.layouts")

require("which-key").add({
  mode = { "n" },

  { "<leader>b", "<cmd>Picker buffers vscode<cr>", desc = "Search buffers" },
  { "<leader>f", "<cmd>Picker files vscode<cr>", desc = "Search files" },
  { "<leader>F", "<cmd>Picker files vscode_all<cr>", desc = "Search files (All)" },

  { "<leader>s", group = "Search" },

  { "<leader>sb", "<cmd>Picker buffers<cr>", desc = "Buffers" },
  { "<leader>sc", "<cmd>Picker colorschemes<cr>", desc = "Colorschemes" },
  { "<leader>sd", "<cmd>Picker diagnostics<cr>", desc = "Diagnostics" },
  { "<leader>sD", "<cmd>Picker diagnostics all<cr>", desc = "Diagnostics (All)" },
  { "<leader>sf", "<cmd>Picker files<cr>", desc = "Files" },
  { "<leader>sF", "<cmd>Picker files all<cr>", desc = "Files (All)" },
  { "<leader>sg", "<cmd>Picker git_diff<cr>", desc = "Git diff" },
  { "<leader>ss", "<cmd>Picker grep<cr>", desc = "Grep" },
  { "<leader>sS", "<cmd>Picker grep all<cr>", desc = "Grep (All)" },
  { "<leader>sh", "<cmd>Picker help<cr>", desc = "Help" },
  { "<leader>sH", "<cmd>Picker highlights<cr>", desc = "Highlights" },
  { "<leader>si", "<cmd>Picker icons vscode<cr>", desc = "Icons" },
  { "<leader>sw", "<cmd>Picker lsp_symbols<cr>", desc = "LSP Symbols" },
  { "<leader>sW", "<cmd>Picker lsp_workspace_symbols<cr>", desc = "LSP Workspace Symbols" },
  { "<leader>sp", "<cmd>Picker projects vscode<cr>", desc = "Projects" },
  { "<leader>sP", "<cmd>Picker pickers vscode<cr>", desc = "Pickers" },
  {
    "<leader>sr",
    function()
      Snacks.picker.resume()
    end,
    desc = "Resume",
  },
  {
    "<leader>st",
    function()
      require("worktree-picker").open()
    end,
    desc = "Worktrees",
  },
})

return {
  prompt = "  ",
  layout = layouts.adaptive_width(layouts.wide, layouts.narrow),
  matcher = { frecency = true },
  ui_select = true,
  config = function(opts)
    require("picker-footer").add(opts)
    require("picker-diff").setup()
  end,
  layouts = { select = layouts.vscode },
  formatters = { file = { filename_first = true, truncate = "left" } },
  sources = {
    gh_pr = {
      actions = {
        gh_codediff_review = {
          desc = "Checkout and review in CodeDiff",
          action = function(picker, item)
            picker:close()

            if item then
              require("gh-review").review(item)
            end
          end,
        },
      },
      win = {
        input = { keys = { ["<M-r>"] = { "gh_codediff_review", mode = { "n", "i" } } } },
        list = { keys = { ["<M-r>"] = "gh_codediff_review" } },
      },
    },
    projects = {
      -- The default action only finds session plugins installed with lazy.nvim
      confirm = "project_open",
      actions = {
        project_open = function(picker, item)
          picker:close()
          if item then
            require("projects").open(item.file)
          end
        end,
        project_open_tab = function(picker, item)
          picker:close()
          if item then
            require("projects").open(item.file, { new_tab = true })
          end
        end,
        project_cd = function(picker, item)
          picker:close()
          if item then
            vim.fn.chdir(item.file, "tabpage")
          end
        end,
        project_files = function(picker, item)
          picker:close()
          if item then
            Snacks.picker.files({ cwd = item.file })
          end
        end,
      },
      win = {
        input = {
          keys = {
            ["<c-e>"] = { "project_files", mode = { "n", "i" } },
            ["<c-t>"] = { "project_open_tab", mode = { "n", "i" } },
            ["<c-w>"] = { "project_cd", mode = { "n", "i" } },
          },
        },
      },
    },
  },
  win = {
    input = {
      keys = {
        ["<c-d>"] = { "preview_scroll_down", mode = { "i", "n" } },
        ["<c-u>"] = { "preview_scroll_up", mode = { "i", "n" } },
        ["<c-l>"] = { "focus_preview", mode = { "n", "i" } },
      },
    },
    list = {
      keys = {
        ["<c-c>"] = "close",
        ["<c-k>"] = "focus_input",
        ["<c-l>"] = "focus_preview",
      },
    },
    preview = {
      keys = {
        ["<c-c>"] = "close",
        ["<c-h>"] = "focus_input",
        ["<c-l>"] = "confirm",
      },
    },
  },
}
