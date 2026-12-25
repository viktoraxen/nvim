--- Switches between projects, and owns what happens when one is saved, left and entered.
local M = {}

--- What belongs to a project besides its files. To keep one more thing per project, add a module
--- with any of these functions:
---   before_save  prepare for `:mksession`
---   after_save   undo `before_save`, also called if saving failed
---   leave        the project is about to be closed
---   enter        another project was opened
local PARTS = { "sidekick-session", "terminal-session", "venv-session" }

local saving = false

local function notify_error(message)
  vim.notify(message, vim.log.levels.ERROR, { title = "Projects" })
end

---Runs a step of every part. One that fails must not stop the others, or the session from being saved.
---@param step "before_save"|"after_save"|"leave"|"enter"
local function run(step)
  for _, name in ipairs(PARTS) do
    local ok, err = pcall(function()
      local part = require(name)
      if part[step] then
        part[step]()
      end
    end)
    if not ok then
      notify_error(("%s: %s failed: %s"):format(name, step, err))
    end
  end
end

local function after_save()
  if saving then
    saving = false
    run("after_save")
  end
end

local function before_save()
  -- Persistence and `:mksession` can both announce the same save
  if saving then
    return
  end
  saving = true
  -- In case saving fails
  vim.schedule(after_save)
  run("before_save")
end

---Closes windows that a session can't restore, unless their buffer has `b:keep_in_session`.
local function close_special_windows()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      local special = vim.list_contains({ "terminal", "help", "nofile" }, vim.bo[buf].buftype)
      if special and not vim.b[buf].keep_in_session then
        pcall(vim.api.nvim_win_close, win, true)
      end
    end
  end
end

local function display_name(buf)
  local name = vim.fn.bufname(buf)
  return name ~= "" and name or "[No Name]"
end

local function is_file(buf)
  return vim.bo[buf].buflisted and vim.bo[buf].buftype == ""
end

---Asks what to do with every unsaved file before doing any of it, so that cancelling changes nothing.
---@return boolean ok false if cancelled, or if a file could not be written
local function resolve_unsaved()
  local to_write = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if is_file(buf) and vim.bo[buf].modified then
      local question = ("Save changes to %q?"):format(display_name(buf))
      local ok, choice = pcall(vim.fn.confirm, question, "&Yes\n&No\n&Cancel")
      if ok and choice == 1 then
        table.insert(to_write, buf)
      elseif not ok or choice ~= 2 then
        return false
      end
    end
  end

  for _, buf in ipairs(to_write) do
    local ok, err = vim.api.nvim_buf_call(buf, function()
      return pcall(vim.cmd.write)
    end)
    if not ok or vim.bo[buf].modified then
      notify_error(("Could not save %q, staying in this project\n%s"):format(display_name(buf), ok and "" or err))
      return false
    end
  end
  return true
end

---Like persistence, which doesn't save a session without files.
local function has_files()
  return vim.iter(vim.api.nvim_list_bufs()):any(function(buf)
    return is_file(buf)
      and vim.api.nvim_buf_get_name(buf) ~= ""
      and not vim.list_contains({ "gitcommit", "gitrebase", "jj" }, vim.bo[buf].filetype)
  end)
end

local function fire(event)
  vim.api.nvim_exec_autocmds("User", { pattern = "Persistence" .. event })
end

---Saves the session like persistence does on exit.
---@return boolean ok
local function save()
  local persistence = require("persistence")
  if not persistence.active() then
    return true
  end

  fire("SavePre")
  local ok, err = true, nil
  if has_files() then
    ok, err = pcall(persistence.save)
    if ok then
      fire("SavePost")
    end
  end
  after_save()

  if not ok then
    notify_error("Could not save the session, staying in this project\n" .. err)
  end
  return ok
end

---Saves and closes the current project.
---@return boolean ok false if it is still open
local function leave()
  if not resolve_unsaved() or not save() then
    return false
  end
  run("leave")

  -- Nothing may end up in the next project's session. The files are wiped, since persistence also
  -- counts deleted buffers when it checks if there is anything to save.
  vim.cmd("silent! tabonly | silent! only | silent! argglobal | silent! %argdelete")
  Snacks.bufdelete({ filter = is_file, force = true, wipe = true })
  -- Set by Neovim when a session is loaded
  vim.v.this_session = ""
  return true
end

---@return boolean loaded false if there was no session, or if it is damaged
local function finish_loading()
  local damaged = vim.g.SessionLoad == 1
  if damaged then
    -- The end of the session file, which unsets this, was never reached
    vim.g.SessionLoad = nil
    notify_error("The session is damaged and was only partly restored")
  end
  run("enter")
  return vim.v.this_session ~= "" and not damaged
end

---Saves and closes the current project, then opens the one in `dir` with its session.
---Opens the file picker if it has none.
---@param dir string
function M.open(dir)
  if vim.fn.isdirectory(dir) == 0 then
    notify_error("The directory is gone: " .. dir)
    return
  end
  if not leave() then
    return
  end
  -- Unlike vim.fn.chdir(), this always changes the global directory
  vim.api.nvim_set_current_dir(dir)
  require("persistence").load()

  if not finish_loading() then
    Snacks.picker.files()
  end
end

---Saves and closes the current project, then restores the session that was last saved before that.
function M.restore_last()
  -- Leaving saves the current session, which makes that the last one
  local session = require("persistence").last()
  if not session then
    vim.notify("There is no session to restore", vim.log.levels.WARN, { title = "Projects" })
    return
  end
  if not leave() then
    return
  end
  fire("LoadPre")
  vim.cmd("silent! source " .. vim.fn.fnameescape(session))
  fire("LoadPost")
  finish_loading()
end

function M.setup()
  local group = vim.api.nvim_create_augroup("projects", { clear = true })

  vim.api.nvim_create_autocmd("SessionWritePre", {
    group = group,
    desc = "Prepare the project for :mksession",
    callback = before_save,
  })

  vim.api.nvim_create_autocmd("SessionWritePost", {
    group = group,
    desc = "Undo the preparations for :mksession",
    callback = after_save,
  })

  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "PersistenceSavePre",
    desc = "Prepare the project for being saved by persistence",
    callback = function()
      -- Persistence saves in an autocommand, where SessionWritePre is not triggered
      before_save()
      close_special_windows()
      -- Persistence names the session after the current directory, which :lcd and :tcd change
      pcall(vim.api.nvim_set_current_dir, vim.fn.getcwd(-1, -1))
    end,
  })

  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "PersistenceSavePost",
    desc = "Undo the preparations for being saved by persistence",
    callback = after_save,
  })
end

return M
