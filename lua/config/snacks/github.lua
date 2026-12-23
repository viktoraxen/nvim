require("which-key").add({
  mode = { "n" },

  { "<leader>gh", group = "GitHub" },

  { "<leader>ghp", "<cmd>Picker gh_pr<cr>", desc = "Pull Requests" },
  {
    "<leader>ghP",
    function()
      Snacks.picker.gh_pr({ state = "all" })
    end,
    desc = "Pull Requests (all)",
  },
  -- { "<leader>ghd", function() Snacks.picker.gh_diff({ pr = 1020 }) end, desc = "Diff" },
})

return {
  enabled = true,
}
