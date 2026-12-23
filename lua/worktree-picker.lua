local M = {}

local function notify_error(message)
  Snacks.notify.error(message, { title = "Worktrees" })
end

---All worktrees of the current repo. Git lists the main checkout first.
local function list_worktrees()
  local result = vim.system({ "git", "worktree", "list", "--porcelain" }, { text = true }):wait()
  if result.code ~= 0 then
    notify_error(vim.trim(result.stderr))
    return {}
  end

  local current = vim.fs.root(vim.fn.getcwd(), ".git")
  local items = {}
  for line in vim.gsplit(result.stdout, "\n") do
    local path = line:match("^worktree (.+)$")
    local branch = line:match("^branch refs/heads/(.+)$")
    local lock_reason = line:match("^locked ?(.*)$")
    if path then
      table.insert(items, {
        path = path,
        name = vim.fs.basename(path),
        text = path,
        main = #items == 0,
        current = path == current,
      })
    elseif branch then
      items[#items].branch = branch
      items[#items].text = items[#items].path .. " " .. branch
    elseif lock_reason then
      items[#items].locked = true
      items[#items].lock_reason = lock_reason
    end
  end
  return items
end

local function count_uncommitted(path)
  local result = vim.system({ "git", "-C", path, "status", "--porcelain" }, { text = true }):wait()
  return result.code == 0 and select(2, result.stdout:gsub("\n", "")) or 0
end

local function redraw(picker)
  picker.list:update({ force = true })
end

---The worktree waiting for a second <c-x>, if any.
local function find_armed(picker)
  for _, item in ipairs(picker:items()) do
    if item.armed then
      return item
    end
  end
end

local function disarm(picker)
  local item = find_armed(picker)
  if item then
    item.armed = false
    redraw(picker)
  end
  return item ~= nil
end

local function remove_worktree(picker, item)
  local cmd = { "git", "worktree", "remove" }
  if item.locked then
    -- Git wants --force twice for a locked worktree
    vim.list_extend(cmd, { "--force", "--force" })
  elseif item.uncommitted > 0 then
    table.insert(cmd, "--force")
  end
  table.insert(cmd, item.path)

  item.armed = false
  item.removing = true
  redraw(picker)

  vim.system(
    cmd,
    { text = true },
    vim.schedule_wrap(function(result)
      item.removing = false
      if result.code == 0 then
        Snacks.notify("Removed worktree `" .. item.name .. "`", { title = "Worktrees" })
      else
        notify_error(vim.trim(result.stderr))
      end
      if not picker.closed then
        picker:refresh()
      end
    end)
  )
end

---The first press arms the removal and shows what would be lost, the second one removes.
local function arm_or_remove(picker, item)
  if not item or item.removing then
    return
  end
  if item.main then
    notify_error("Cannot remove the main checkout")
    return
  end
  if item.current then
    notify_error("Cannot remove the worktree nvim is in")
    return
  end

  local uncommitted = count_uncommitted(item.path)
  -- Ask again if files changed since the warning was shown
  if item.armed and item.uncommitted == uncommitted then
    remove_worktree(picker, item)
    return
  end

  disarm(picker)
  item.armed = true
  item.uncommitted = uncommitted
  redraw(picker)
end

---Cancels an armed removal, otherwise does what <Esc> normally does in the picker.
local function disarm_or_escape(picker)
  if disarm(picker) then
    return
  end
  if vim.fn.mode():sub(1, 1) == "i" then
    vim.cmd.stopinsert()
  else
    picker:action("cancel")
  end
end

---Switches nvim to the worktree and restores its session.
local function switch_to_worktree(picker, item)
  picker:close()
  if not item or item.current then
    return
  end
  if vim.fn.isdirectory(item.path) == 0 then
    notify_error("The directory is gone: " .. item.path)
    return
  end
  require("projects").open(item.path)
end

local function diff_worktree(picker, item)
  picker:close()
  if item then
    vim.cmd("CodeDiff --repo " .. vim.fn.fnameescape(item.path))
  end
end

---The worktree nvim is in, even if the search has filtered it out.
local function find_current(picker)
  for _, item in ipairs(picker.finder.items) do
    if item.current then
      return item
    end
  end
end

local function load_changes(picker, item, target)
  item.loading = true
  require("worktree-changes").load(item.path, target.path, function(changes, err)
    item.loading = false
    item.changes = changes
    item.changes_error = err
    if not picker.closed and picker.preview.item == item then
      picker.preview:show(picker, { force = true })
      picker:update_titles()
    end
  end)
end

local function show_message(preview, message, hl)
  preview:reset()
  preview:minimal()
  preview:set_lines({ message })
  local buf = preview.win.buf
  vim.api.nvim_buf_set_extmark(buf, preview:ns(), 0, 0, { end_row = vim.api.nvim_buf_line_count(buf), hl_group = hl })
end

---Shows the diff that <a-a> applies to the current worktree.
local function preview_changes(ctx)
  local item = ctx.item
  local target = find_current(ctx.picker)
  local changes = item.changes

  if changes and changes.patch ~= "" then
    item.diff = changes.patch
    Snacks.picker.preview.diff(ctx)
    ctx.preview:set_title("Changes to apply to " .. (target.branch or target.name))
    return
  end

  if not target or item.current then
    show_message(ctx.preview, "Nvim is in this worktree", "Comment")
  elseif item.changes_error then
    show_message(ctx.preview, item.changes_error, "DiagnosticError")
  elseif not changes then
    show_message(ctx.preview, "Loading changes...", "Comment")
    if not item.loading then
      load_changes(ctx.picker, item, target)
    end
  elseif #changes.conflicts > 0 then
    show_message(
      ctx.preview,
      "Cannot apply, conflicts in:\n" .. table.concat(changes.conflicts, "\n"),
      "DiagnosticWarn"
    )
  else
    show_message(ctx.preview, "No changes to apply", "Comment")
  end
end

local function has_unsaved_files(dir)
  return vim.iter(vim.api.nvim_list_bufs()):any(function(buf)
    return vim.bo[buf].modified
      and vim.bo[buf].buftype == ""
      and vim.fs.relpath(dir, vim.api.nvim_buf_get_name(buf)) ~= nil
  end)
end

---Applies exactly the previewed diff to the current worktree, as unstaged changes.
local function apply_changes(picker, item)
  local target = find_current(picker)
  if not item or not target or item.current or item.applying then
    return
  end
  if not item.changes then
    notify_error(item.changes_error or "The changes are still loading")
    return
  end
  if #item.changes.conflicts > 0 then
    notify_error("Cannot apply `" .. item.name .. "`, it has conflicts")
    return
  end
  if item.changes.patch == "" then
    Snacks.notify("No changes to apply", { title = "Worktrees" })
    return
  end
  if has_unsaved_files(target.path) then
    notify_error("Save your files before applying")
    return
  end

  item.applying = true
  require("worktree-changes").apply(item.changes.patch, target.path, function(err)
    item.applying = false
    if err then
      notify_error("Nothing was applied:\n" .. err)
    else
      Snacks.notify(("Applied `%s` to `%s`"):format(item.name, target.branch or target.name), { title = "Worktrees" })
      vim.cmd.checktime()
    end
    if not picker.closed then
      picker:refresh()
    end
  end)
end

---What removing the worktree would override or lose. The list can be narrow, so the risks come first.
local function removal_warning(item)
  local risks = {}
  if item.uncommitted > 0 then
    table.insert(risks, ("LOSES %d files"):format(item.uncommitted))
  end
  if item.locked then
    table.insert(risks, "LOCKED")
  end
  if #risks == 0 then
    return nil
  end
  local reason = item.locked and item.lock_reason ~= "" and " (" .. item.lock_reason .. ")" or ""
  return table.concat(risks, ", ") .. ", <c-x> again" .. reason
end

local function format_worktree(item)
  local branch = item.branch or "detached"
  local status = { branch .. (item.locked and " (locked)" or ""), "SnacksPickerComment" }
  if item.removing then
    status = { "removing...", "DiagnosticWarn" }
  elseif item.armed and removal_warning(item) then
    status = { removal_warning(item), "DiagnosticError" }
  elseif item.armed then
    status = { "<c-x> again to remove", "DiagnosticWarn" }
  end
  return { { item.current and "● " or "  ", "DiagnosticOk" }, { item.name }, { " " }, status }
end

---Lists the keys and what they do, shown below the preview.
local function keys_footer()
  local footer = {}
  for _, hint in ipairs({
    { "<cr>", "switch" },
    { "<a-a>", "apply" },
    { "<a-d>", "diff" },
    { "<c-x>", "remove" },
  }) do
    vim.list_extend(footer, {
      { " " .. hint[1] .. " ", "SnacksFooterKey" },
      { hint[2] .. " ", "SnacksPickerComment" },
    })
  end
  return footer
end

---Pick a worktree. <CR> switches nvim to it, <a-a> applies the previewed changes to the current
---worktree and <a-d> opens it in CodeDiff. <c-x> twice removes it but keeps its branch, <Esc> or
---moving to another worktree after the first <c-x> cancels.
function M.open()
  local keys = {
    ["<a-a>"] = { "worktree_apply", mode = { "n", "i" }, desc = "Apply to current worktree" },
    ["<a-d>"] = { "worktree_diff", mode = { "n", "i" }, desc = "Open in CodeDiff" },
    ["<c-x>"] = { "worktree_remove", mode = { "n", "i" }, desc = "Remove worktree" },
    ["<Esc>"] = { "worktree_escape", mode = { "n", "i" }, desc = "Cancel" },
  }

  Snacks.picker.pick({
    title = "Worktrees",
    finder = list_worktrees,
    format = format_worktree,
    preview = preview_changes,
    confirm = switch_to_worktree,
    on_change = function(picker, item)
      if find_armed(picker) ~= item then
        disarm(picker)
      end
    end,
    actions = {
      worktree_apply = apply_changes,
      worktree_diff = diff_worktree,
      worktree_remove = arm_or_remove,
      worktree_escape = disarm_or_escape,
    },
    win = {
      input = { keys = keys },
      list = { keys = keys },
      preview = {
        footer = keys_footer(),
        -- The footer should hold true when the preview is focused too
        keys = vim.tbl_extend("force", { ["<CR>"] = "confirm" }, keys),
      },
    },
  })
end

return M
