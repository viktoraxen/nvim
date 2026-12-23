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

  local items = {}
  for line in vim.gsplit(result.stdout, "\n") do
    local path = line:match("^worktree (.+)$")
    local branch = line:match("^branch refs/heads/(.+)$")
    if path then
      table.insert(items, {
        path = path,
        name = vim.fs.basename(path),
        text = path,
        main = #items == 0,
      })
    elseif branch then
      items[#items].branch = branch
      items[#items].text = items[#items].path .. " " .. branch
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
  local cmd = { "git", "worktree", "remove", item.path }
  if item.uncommitted > 0 then
    table.insert(cmd, 4, "--force")
  end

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
  if vim.fs.relpath(item.path, vim.fn.getcwd()) then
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

local function format_worktree(item)
  local status = { item.branch or "detached", "SnacksPickerComment" }
  if item.removing then
    status = { "removing...", "DiagnosticWarn" }
  elseif item.armed and item.uncommitted > 0 then
    status = { ("<c-x> again to remove and LOSE %d uncommitted files"):format(item.uncommitted), "DiagnosticError" }
  elseif item.armed then
    status = { "<c-x> again to remove", "DiagnosticWarn" }
  end
  return { { item.name }, { " " }, status }
end

---Pick a worktree to open in CodeDiff. <c-x> twice removes the selected worktree but keeps its
---branch, <Esc> or moving to another worktree after the first <c-x> cancels.
function M.open()
  local keys = {
    ["<c-x>"] = { "worktree_remove", mode = { "n", "i" }, desc = "Remove worktree" },
    ["<Esc>"] = { "worktree_escape", mode = { "n", "i" }, desc = "Cancel" },
  }

  Snacks.picker.pick({
    title = "Worktrees",
    finder = list_worktrees,
    format = format_worktree,
    layout = { preset = "select" },
    confirm = function(picker, item)
      picker:close()
      if item then
        vim.cmd("CodeDiff --repo " .. vim.fn.fnameescape(item.path))
      end
    end,
    on_change = function(picker, item)
      if find_armed(picker) ~= item then
        disarm(picker)
      end
    end,
    actions = {
      worktree_remove = arm_or_remove,
      worktree_escape = disarm_or_escape,
    },
    win = {
      input = { keys = keys },
      list = { keys = keys },
    },
  })
end

return M
