vim.schedule(function()
  -- Local plugin, in pack/local/opt/gh-review.nvim
  vim.cmd.packadd("gh-review.nvim")

  local gh = require("gh-review")

  -- after Snacks.setup, since it loads snacks.gh
  gh.setup()

  require("which-key").add({
    { "<leader>gh", group = "GitHub" },

    { "<leader>ghr", gh.review_current, desc = "Review current branch PR in CodeDiff" },
    { "<leader>gho", gh.open, desc = "Open PR conversation" },
    { "<leader>gha", gh.actions, desc = "PR actions" },

    { "<leader>ghc", gh.comment, desc = "Comment on line(s)", mode = { "n", "x" } },
    { "<leader>ghs", gh.start_review, desc = "Start review" },
    { "<leader>ghS", gh.submit_review, desc = "Submit review" },
    { "<leader>ghk", gh.show_comments, desc = "Show comments on line" },
    { "<leader>ghl", gh.reload_comments, desc = "Reload comments" },
  })
end)
