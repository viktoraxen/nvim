if vim.g.loaded_gh_review then
  return
end
vim.g.loaded_gh_review = true

-- :GhReview <subcommand>
local commands = {
  current = "review_current",
  comment = "comment",
  show = "show_comments",
  viewed = "toggle_viewed",
  reload = "reload_comments",
  start = "start_review",
  submit = "submit_review",
  actions = "actions",
  open = "open",
}

vim.api.nvim_create_user_command("GhReview", function(args)
  local fn = commands[args.fargs[1] or "current"]
  if not fn then
    return vim.notify("GhReview: unknown subcommand " .. args.fargs[1], vim.log.levels.ERROR)
  end
  if fn == "comment" and args.range > 0 then
    return require("gh-review").comment({ args.line1, args.line2 })
  end
  require("gh-review")[fn]()
end, {
  nargs = "?",
  range = true,
  desc = "Review GitHub pull requests in CodeDiff",
  complete = function(arg)
    return vim.tbl_filter(function(name)
      return vim.startswith(name, arg)
    end, vim.tbl_keys(commands))
  end,
})
