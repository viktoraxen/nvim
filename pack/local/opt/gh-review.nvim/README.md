# gh-review.nvim

Review GitHub pull requests in [codediff.nvim](https://github.com/esmuellert/codediff.nvim),
with [snacks.nvim](https://github.com/folke/snacks.nvim)'s `gh` module fetching PRs and
running review actions.

- Check out a PR and open its merge-base diff in CodeDiff. The right side is the
  working tree, so LSP and editing work as usual. Untracked files are hidden,
  since they are not part of the PR: `git add` a new file and refresh to see it.
- Comment on a line or a selection from either side of the diff, in an editor
  that opens inline below the line. Comments always go into your pending
  review, which is started if needed, so nothing is visible until you submit.
  A multi-line selection on the new side is prefilled with a suggestion block.
- Review comments are shown at the end of their lines, and the full threads in
  a float.
- The explorer shows which files have review comments, and which you have
  reviewed. Marking a file as reviewed sets GitHub's "Viewed" checkbox, so it is
  shared with the PR's "Files changed" page, and GitHub flags files that
  changed since.
- The statusline can show the PR being reviewed and its pending comment count.

## Requirements

- Neovim 0.13+
- [snacks.nvim](https://github.com/folke/snacks.nvim) with `gh` enabled
- [codediff.nvim](https://github.com/esmuellert/codediff.nvim) 4.2.0+ (for its public Lua API)
- `gh` (logged in) and `git`

Run `:checkhealth gh-review` to verify. It checks every snacks.gh and codediff
touchpoint the plugin relies on.

## Dependencies and updates

- **codediff.nvim**: its documented Lua API (`get_session`), the `:CodeDiff`
  command and its `User CodeDiffOpen/Close/Render` events are used, all in
  `lua/gh-review/codediff.lua`. Pinning to `>=4.2.0 <5` is safe. The explorer
  badges wrap the file formatter (yours, if you set `explorer.formatters.file`)
  and use the explorer's internal tree to redraw it and find the file under the
  cursor. Untracked files are hidden by wrapping the internal functions that
  create a view and reread its files. All of that is feature-detected and covered
  by `:checkhealth gh-review`.
- **snacks.nvim**: snacks.gh has no documented Lua API, so its internals are
  used: `api.view` (fetching PRs, sharing snacks' cache), `api.refresh`
  (wrapped, to reload comments after snacks.gh actions), the review actions by
  name, and an entry added to its actions menu. They are all in
  `lua/gh-review/snacks.lua`, feature-detected, and degrade with a message.
  After updating snacks, check `git log <old>..<new> -- lua/snacks/gh` and run
  `:checkhealth gh-review`.
- Comments are posted with this plugin's own GraphQL mutations through
  `gh api graphql`, not through snacks.gh.

## Setup

Call `setup()` after snacks.nvim is set up:

```lua
require("gh-review").setup({
  -- defaults
  pending_timeout = 30, -- seconds a PR waits for its CodeDiff view to open
  statusline = true, -- track the review status for `status()`
  comments = { enabled = true, sign = "" },
  explorer = {
    enabled = true, -- badges on the files in the explorer
    comments = "\u{f075}", -- before the number of review comments
    viewed = "✓", -- marked as viewed
    changed = "●", -- changed since it was marked as viewed
  },
  editor = { border = "rounded", min_height = 3 },
  snacks_action = true, -- "Review in CodeDiff" in the snacks.gh actions menu
})
```

No keymaps are set. Example:

```lua
local gh = require("gh-review")
vim.keymap.set("n", "<leader>ghr", gh.review_current, { desc = "Review current branch PR" })
vim.keymap.set({ "n", "x" }, "<leader>ghc", gh.comment, { desc = "Comment on line(s)" })
vim.keymap.set("n", "<leader>ghk", gh.show_comments, { desc = "Show comments on line" })
vim.keymap.set("n", "<leader>ghv", gh.toggle_viewed, { desc = "Toggle file viewed" })
vim.keymap.set("n", "<leader>ghl", gh.reload_comments, { desc = "Reload comments" })
vim.keymap.set("n", "<leader>ghs", gh.start_review, { desc = "Start review" })
vim.keymap.set("n", "<leader>ghS", gh.submit_review, { desc = "Submit review" })
vim.keymap.set("n", "<leader>gha", gh.actions, { desc = "PR actions" })
vim.keymap.set("n", "<leader>gho", gh.open, { desc = "Open PR conversation" })
```

To check out and review a PR from the snacks `gh_pr` picker:

```lua
Snacks.picker.gh_pr({
  actions = {
    gh_codediff_review = function(picker, item)
      picker:close()
      require("gh-review").review(item)
    end,
  },
  win = { input = { keys = { ["<M-r>"] = { "gh_codediff_review", mode = { "n", "i" } } } } },
})
```

## Commands

`:GhReview [subcommand]`, where the subcommand is one of `current` (default),
`comment` (accepts a range), `show`, `viewed`, `reload`, `start`, `submit`, `actions` and
`open`.

## API

| Function | |
|---|---|
| `review(item)` | `gh pr checkout` the PR (`{repo, number}` or a snacks.gh item) and open it in CodeDiff |
| `review_current()` | Open the PR of the current branch in CodeDiff, without checking out |
| `comment(range?)` | Comment on the cursor line, visual selection or `{first, last}` lines |
| `show_comments()` | Show the review threads on the cursor line |
| `toggle_viewed()` | Mark the file as viewed on GitHub, or unmark it: the file under the cursor in the explorer, else the one in the diff |
| `reload_comments()` | Refetch the review comments and viewed files |
| `start_review()` | Start a pending review |
| `submit_review()` | Submit the pending review, or approve / request changes / comment |
| `actions()` | All snacks.gh actions for the PR |
| `open()` | Open the PR conversation in a new tab |
| `status()` | Statusline text and highlight group, or `nil` |

## Highlights

`GhReviewComment`, `GhReviewPending`, `GhReviewOutdated`,
`GhReviewFileComments`, `GhReviewFilePending`, `GhReviewFileViewed`,
`GhReviewFileChanged`, `GhReviewStatus`,
`GhReviewStatusPending`, `GhReviewEditorBorder` and `GhReviewEditorTitle`, all
linked to defaults.
