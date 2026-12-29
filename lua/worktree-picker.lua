local worktree_changes = require("worktree-changes")
local worktrees = require("worktrees")

local M = {}

---@param level? integer info by default
local function notify(message, level)
  vim.notify(message, level or vim.log.levels.INFO, { title = "Worktrees" })
end

local function notify_error(message)
  notify(message, vim.log.levels.ERROR)
end

---The worktrees of the current repo as picker items, which know what worktree to apply changes to.
---@async
local function load_items()
  local items, err = worktrees.list(vim.fn.getcwd())
  if not items then
    notify_error(err)
    return {}
  end

  local current = vim.iter(items):find(function(item)
    return item.current
  end)
  for _, item in ipairs(items) do
    item.text = item.path .. " " .. (item.branch or "")
    item.target = item ~= current and current or nil
  end
  return items
end

-- The functions below use parts of Snacks that aren't documented, so look here first if the picker
-- breaks after an update.

---Lists the worktrees in a task, while the picker's own coroutine is suspended.
local function find_items(_, ctx)
  return function(add)
    local items = {}
    local task = vim.async.run(function()
      vim.async.await(vim.schedule) -- Snacks calls this in a fast event
      items = load_items()
    end)
    task:raise_on_error()
    task:on_complete(function()
      ctx.async:resume()
    end)
    while not task:completed() do
      ctx.async:suspend()
    end
    for _, item in ipairs(items) do
      add(item)
    end
  end
end

local function redraw(picker)
  picker.list:update({ force = true })
end

---Renders the preview again if it still shows the item.
local function redraw_preview(picker, item)
  if not picker.closed and picker.preview.item == item then
    picker.preview:show(picker, { force = true })
    picker:update_titles()
  end
end

local function show_message(preview, message, hl)
  preview:reset()
  preview:minimal()
  preview:set_lines({ message })
  local buf = preview.win.buf
  vim.api.nvim_buf_set_extmark(buf, preview:ns(), 0, 0, { end_row = vim.api.nvim_buf_line_count(buf), hl_group = hl })
end

local function show_diff(ctx, diff, title)
  ctx.item.diff = diff
  Snacks.picker.preview.diff(ctx)
  ctx.preview:set_title(title)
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

---@async
local function remove_worktree(picker, item, risks)
  item.armed = false
  item.removing = true
  redraw(picker)

  local ok, err = pcall(worktrees.remove, item, risks)
  item.removing = false
  if not ok then
    notify_error(err)
  else
    notify("Removed worktree `" .. item.name .. "`")
  end
  if not picker.closed then
    picker:refresh()
  end
end

---The first press arms the removal and shows what would be lost, the second one removes.
---@async
local function arm_or_remove(picker, item)
  local armed = item.armed
  item.checking = true
  local risks, err = worktrees.check(item)
  item.checking = false
  if picker.closed or picker:current() ~= item or item.armed ~= armed then
    return -- Closed, moved or cancelled in the meantime
  end
  if not risks then
    disarm(picker)
    notify_error(err)
    return
  end

  if item.armed and item.risks.state == risks.state then
    remove_worktree(picker, item, risks)
    return
  end
  if item.armed then
    notify("`" .. item.name .. "` just changed, <c-x> again to remove", vim.log.levels.WARN)
  end

  disarm(picker)
  item.armed = true
  item.risks = risks
  redraw(picker)
end

local function start_arm_or_remove(picker, item)
  if item and not item.checking and not item.removing then
    vim.async.run(arm_or_remove, picker, item):raise_on_error()
  end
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
  require("projects").open(item.path)
end

---Shows everything that changed since the worktree branched off from the current one, both committed
---and uncommitted. The current worktree has nothing to compare with, so it only shows the latter.
local function diff_worktree(picker, item)
  picker:close()
  if not item then
    return
  end
  local command = "CodeDiff --repo " .. vim.fn.fnameescape(item.path)
  if item.target then
    command = command .. " " .. item.target.head .. "..."
  end
  vim.cmd(command)
end

---@async
local function load_changes(picker, item)
  item.loading = true
  local ok, result = pcall(worktree_changes.load, item, item.target)
  item.loading = false
  if ok then
    item.changes = result
  else
    item.changes_error = result
  end
  redraw_preview(picker, item)
end

---Shows the diff that <a-a> applies to the current worktree.
local function preview_changes(ctx)
  local item = ctx.item
  local target = item.target
  local changes = item.changes

  if item.current then
    show_message(ctx.preview, "Nvim is in this worktree", "Comment")
  elseif not target then
    show_message(ctx.preview, "Nvim isn't in a worktree to apply changes to", "Comment")
  elseif item.changes_error then
    show_message(ctx.preview, item.changes_error, "DiagnosticError")
  elseif not changes then
    show_message(ctx.preview, "Loading changes...", "Comment")
    if not item.loading then
      vim.async.run(load_changes, ctx.picker, item):raise_on_error()
    end
  elseif #changes.conflicts > 0 then
    show_message(
      ctx.preview,
      "Cannot apply, conflicts in:\n" .. table.concat(changes.conflicts, "\n"),
      "DiagnosticWarn"
    )
  elseif changes.patch ~= "" then
    local skipped = #changes.submodules > 0 and ", except submodules" or ""
    show_diff(ctx, changes.patch, "Changes to apply to " .. (target.branch or target.name) .. skipped)
  elseif #changes.submodules > 0 then
    show_message(
      ctx.preview,
      "Only submodules changed, which can't be applied:\n" .. table.concat(changes.submodules, "\n"),
      "DiagnosticWarn"
    )
  else
    show_message(ctx.preview, "No changes to apply", "Comment")
  end
end

---Applies exactly the previewed diff to the current worktree, as unstaged changes.
local function apply_changes(picker, item)
  local target = item and item.target
  if not target or item.applying then
    return
  end
  local changes = item.changes
  if not changes then
    notify_error(item.changes_error or "The changes are still loading")
    return
  end
  if #changes.conflicts > 0 then
    notify_error("Cannot apply `" .. item.name .. "`, it has conflicts")
    return
  end
  local skipped = #changes.submodules > 0
      and "\nSubmodules can't be applied: " .. table.concat(changes.submodules, ", ")
    or ""
  if changes.patch == "" then
    notify("No changes to apply" .. skipped)
    return
  end
  for _, worktree in ipairs({ item, target }) do
    local unsaved = worktrees.find_unsaved(worktree)
    if unsaved then
      notify_error(("Save `%s` in `%s` before applying"):format(unsaved, worktree.name))
      return
    end
  end

  item.applying = true
  vim.async
    .run(function()
      local ok, err = pcall(worktree_changes.apply, changes.patch, target)
      item.applying = false
      if not ok then
        notify_error(err)
      else
        local message = ("Applied `%s` to `%s`"):format(item.name, target.branch or target.name)
        notify(message .. skipped)
      end
      -- Also after an error, since some files may have changed
      vim.cmd.checktime()
      if not picker.closed then
        picker:refresh()
      end
    end)
    :raise_on_error()
end

local function count(number, noun)
  return ("%d %s%s"):format(number, noun, number == 1 and "" or "s")
end

---What removing the worktree would override or lose. The list can be narrow, so the risks come first.
local function format_risks(risks)
  local lost = {}
  if risks.files > 0 then
    table.insert(lost, count(risks.files, "file"))
  end
  if risks.commits > 0 then
    table.insert(lost, count(risks.commits, "commit"))
  end

  local warnings = {}
  if #lost > 0 then
    table.insert(warnings, "LOSES " .. table.concat(lost, " + "))
  end
  if risks.lock_reason then
    table.insert(warnings, "LOCKED")
  end

  local notes = {}
  if (risks.lock_reason or "") ~= "" then
    table.insert(notes, risks.lock_reason)
  end
  if risks.ignored > 0 then
    table.insert(notes, risks.ignored .. " ignored")
  end
  local note = #notes > 0 and " (" .. table.concat(notes, ", ") .. ")" or ""

  if #warnings == 0 then
    return { "<c-x> again to remove" .. note, "DiagnosticWarn" }
  end
  return { table.concat(warnings, ", ") .. ", <c-x> again" .. note, "DiagnosticError" }
end

local function format_worktree(item)
  local status = { (item.branch or "detached") .. (item.lock_reason and " (locked)" or ""), "SnacksPickerComment" }
  if item.removing then
    status = { "removing...", "DiagnosticWarn" }
  elseif item.armed then
    status = format_risks(item.risks)
  end
  return { { item.current and "● " or "  ", "DiagnosticOk" }, { item.name }, { " " }, status }
end

---Everything the picker's keys do. Those with a label are listed below the preview.
local mappings = {
  { key = "<CR>", label = "switch", desc = "Switch to worktree", name = "worktree_switch", run = switch_to_worktree },
  { key = "<a-a>", label = "apply", desc = "Apply to current worktree", name = "worktree_apply", run = apply_changes },
  { key = "<a-d>", label = "diff", desc = "Open in CodeDiff", name = "worktree_diff", run = diff_worktree },
  { key = "<c-x>", label = "remove", desc = "Remove worktree", name = "worktree_remove", run = start_arm_or_remove },
  { key = "<Esc>", desc = "Cancel", name = "worktree_escape", run = disarm_or_escape },
}

---Pick a worktree. <CR> switches nvim to it, <a-a> applies the previewed changes to the current
---worktree and <a-d> opens it in CodeDiff. <c-x> twice removes it but keeps its branch, <Esc> or
---moving to another worktree after the first <c-x> cancels.
function M.open()
  local actions, keys, labeled = {}, {}, {}
  for _, mapping in ipairs(mappings) do
    actions[mapping.name] = mapping.run
    keys[mapping.key] = { mapping.name, mode = { "n", "i" }, desc = mapping.desc }
    if mapping.label then
      table.insert(labeled, mapping)
    end
  end

  Snacks.picker.pick({
    title = "Worktrees",
    finder = find_items,
    format = format_worktree,
    preview = preview_changes,
    confirm = "worktree_switch",
    on_change = function(picker, item)
      if find_armed(picker) ~= item then
        disarm(picker)
      end
    end,
    actions = actions,
    win = {
      input = { keys = keys },
      list = { keys = keys },
      -- The footer should hold true when the preview is focused too
      preview = { keys = keys, footer = require("picker-footer").build(labeled) },
    },
  })
end

return M
