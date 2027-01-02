---Switches between projects, and owns what happens when one is saved, left and entered.
---Every tab belongs to a project, and each open project is saved to a session of its own.
local M = {}

---What belongs to a project besides its files. To keep one more thing per project, add a module
---with any of these functions:
---  before_save  prepare for `:mksession`
---  after_save   undo `before_save`, also called if saving failed
---  leave        the project is about to be closed, other projects can stay open
---  enter        another project was opened
---The last two get the project as their argument.
local PARTS = { "sidekick-session", "terminal-session", "venv-session" }

---@class projects.Project
---@field dir string
---@field tabs integer[]
---@field owns fun(buf: integer): boolean

local saving = false

---Buffer -> the project it was added in, or false for the one in the global directory.
---@type table<integer, string|false>
local buffer_projects = {}

local function notify_error(message)
  vim.notify(message, vim.log.levels.ERROR, { title = "Projects" })
end

---Runs a step of every part. One that fails must not stop the others, or the session from being saved.
---@param step "before_save"|"after_save"|"leave"|"enter"
---@param project? projects.Project
local function run(step, project)
  for _, name in ipairs(PARTS) do
    local ok, err = pcall(function()
      local part = require(name)
      if part[step] then
        part[step](project)
      end
    end)
    if not ok then
      notify_error(("%s: %s failed: %s"):format(name, step, err))
    end
  end
end

local function after_save()
  vim.g.ProjectTabs = nil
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

local function fire(event)
  vim.api.nvim_exec_autocmds("User", { pattern = "Persistence" .. event })
end

---The directory of the project that a tab belongs to. Changing the directory of the tab doesn't
---change this, or its files would replace the session of another project.
---Only projects opened next to another one have `t:project`.
---@param tab integer
---@return string
local function get_project_dir(tab)
  return vim.t[tab].project or vim.fn.getcwd(-1, -1)
end

---@param dir string
---@param ignored_tab? integer
---@return projects.Project
local function get_project(dir, ignored_tab)
  local tabs = vim.tbl_filter(function(tab)
    return tab ~= ignored_tab and get_project_dir(tab) == dir
  end, vim.api.nvim_list_tabpages())
  local global_dir = vim.fn.getcwd(-1, -1)
  return {
    dir = dir,
    tabs = tabs,
    owns = function(buf)
      return (buffer_projects[buf] or global_dir) == dir
    end,
  }
end

---@param buf integer
---@param tabs integer[]
local function is_shown_in(buf, tabs)
  return vim.iter(vim.fn.win_findbuf(buf)):any(function(win)
    return vim.list_contains(tabs, vim.api.nvim_win_get_tabpage(win))
  end)
end

---Closes windows that a session can't restore, unless their buffer has `b:keep_in_session`.
---@param project projects.Project
local function close_special_windows(project)
  for _, tab in ipairs(project.tabs) do
    local wins = vim.api.nvim_tabpage_is_valid(tab) and vim.api.nvim_tabpage_list_wins(tab) or {}
    for _, win in ipairs(wins) do
      if vim.api.nvim_win_is_valid(win) then
        local buf = vim.api.nvim_win_get_buf(win)
        local special = vim.list_contains({ "terminal", "help", "nofile" }, vim.bo[buf].buftype)
        if special and not vim.b[buf].keep_in_session then
          pcall(vim.api.nvim_win_close, win, true)
        end
      end
    end
  end
  project.tabs = vim.tbl_filter(vim.api.nvim_tabpage_is_valid, project.tabs)
end

local function display_name(buf)
  local name = vim.fn.bufname(buf)
  return name ~= "" and name or "[No Name]"
end

local function is_file(buf)
  return vim.bo[buf].buflisted and vim.bo[buf].buftype == ""
end

---The files that are closed together with the project: not those that another project shows.
---@param project projects.Project
---@return integer[]
local function get_files_to_close(project)
  local other_tabs = vim.tbl_filter(function(tab)
    return not vim.list_contains(project.tabs, tab)
  end, vim.api.nvim_list_tabpages())
  return vim.tbl_filter(function(buf)
    return is_file(buf) and (project.owns(buf) or is_shown_in(buf, project.tabs)) and not is_shown_in(buf, other_tabs)
  end, vim.api.nvim_list_bufs())
end

---Asks what to do with every unsaved file before doing any of it, so that cancelling changes nothing.
---@param project projects.Project
---@return boolean ok false if cancelled, or if a file could not be written
local function resolve_unsaved(project)
  local to_write = {}
  for _, buf in ipairs(get_files_to_close(project)) do
    if vim.bo[buf].modified then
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

---Opens an empty tab without the autocommands that treat it as one opened by the user.
---@return integer
local function open_empty_tab()
  local eventignore = vim.o.eventignore
  vim.o.eventignore = "TabNew,TabNewEntered"
  local ok, err = pcall(vim.cmd.tabnew)
  vim.o.eventignore = eventignore
  if not ok then
    error(err, 0)
  end
  return vim.api.nvim_get_current_tabpage()
end

---@param tab integer
local function close_tab(tab)
  if vim.api.nvim_tabpage_is_valid(tab) and #vim.api.nvim_list_tabpages() > 1 then
    vim.cmd.tabclose({ vim.api.nvim_tabpage_get_number(tab), bang = true })
  end
end

---Leaves only some of the tabs in a session of several. `:mksession` writes the tabs after
---`tabrewind`, separated by `tabnext`, and then selects one with `tabnext {number}`.
---@param lines string[]
---@param numbers integer[] the tabs to keep
---@param current integer the tab to select
---@return string[]
local function keep_tabs(lines, numbers, current)
  local result = {}
  local number = nil ---@type integer? the tab that the line is about
  local complete = false
  for _, line in ipairs(lines) do
    if line == "tabrewind" then
      for _ = 2, #numbers do
        table.insert(result, "tabnew +setlocal\\ bufhidden=wipe")
      end
      table.insert(result, line)
      number = 1
    elseif number and line == "tabnext" then
      number = number + 1
      if number > numbers[1] and vim.list_contains(numbers, number) then
        table.insert(result, line)
      end
    elseif number and line:match("^tabnext %d+$") then
      local index = vim.fn.index(numbers, current) + 1
      table.insert(result, "tabnext " .. math.max(index, 1))
      number, complete = nil, true
    elseif number and not vim.list_contains(numbers, number) then
      -- Left out, as it is about another tab
    elseif not vim.startswith(line, "tabnew ") then
      table.insert(result, line)
    end
  end
  if not complete then
    error("Unexpected session format", 0)
  end
  return result
end

---Writes the session of a project. Has to run in an empty tab, which isn't saved.
---@param project projects.Project
---@param current_tab integer
---@return string path
local function write_session(project, current_tab)
  -- Paths are saved relative to the directory, which also names the session
  vim.api.nvim_set_current_dir(project.dir)

  local path = vim.fn.tempname()
  vim.cmd("mksession! " .. vim.fn.fnameescape(path))
  -- All projects share the argument list. Those of this one are relative to its directory.
  local lines = vim.tbl_filter(function(line)
    return not line:match("^%$argadd [~/]")
  end, vim.fn.readfile(path))
  vim.fn.delete(path)

  -- The empty tab, if all others were closed because a session can't restore them
  local tabs = #project.tabs > 0 and project.tabs or { vim.api.nvim_get_current_tabpage() }
  local numbers = vim.tbl_map(vim.api.nvim_tabpage_get_number, tabs)
  local current = vim.api.nvim_tabpage_is_valid(current_tab) and vim.api.nvim_tabpage_get_number(current_tab) or 0
  local session = require("persistence").current()
  if vim.fn.writefile(keep_tabs(lines, numbers, current), session) ~= 0 then
    error("Could not write the file", 0)
  end
  return session
end

---Saves the session of a project, like persistence does on exit. Has to run in an empty tab.
---@param project projects.Project
---@param current_tab integer the tab to select when the session is loaded
---@return boolean ok, string? path the session, if there was anything to save
local function save(project, current_tab)
  if vim.fn.isdirectory(project.dir) == 0 then
    return true
  end

  fire("SavePre")
  before_save()
  close_special_windows(project)

  local function belongs(buf)
    return project.owns(buf) or is_shown_in(buf, project.tabs)
  end
  -- Like persistence, which doesn't save a session without files
  local has_files = vim.iter(vim.api.nvim_list_bufs()):any(function(buf)
    return belongs(buf)
      and is_file(buf)
      and vim.api.nvim_buf_get_name(buf) ~= ""
      and not vim.list_contains({ "gitcommit", "gitrebase", "jj" }, vim.bo[buf].filetype)
  end)

  local ok, result = true, nil
  if has_files then
    -- Every listed buffer is saved
    local others = vim.tbl_filter(function(buf)
      return vim.bo[buf].buflisted and not belongs(buf)
    end, vim.api.nvim_list_bufs())
    local global_dir = vim.fn.getcwd(-1, -1)
    local eventignore = vim.o.eventignore
    vim.o.eventignore = "all"
    for _, buf in ipairs(others) do
      vim.bo[buf].buflisted = false
    end
    ok, result = pcall(write_session, project, current_tab)
    for _, buf in ipairs(others) do
      vim.bo[buf].buflisted = true
    end
    pcall(vim.api.nvim_set_current_dir, global_dir)
    vim.o.eventignore = eventignore
  end
  after_save()

  if not ok then
    notify_error(("Could not save the session of %s\n%s"):format(project.dir, result))
    return false
  elseif has_files then
    fire("SavePost")
  end
  return true, result
end

---Saves and closes a project. Has to run in an empty tab, which stays open.
---@param project projects.Project
---@param current_tab integer
---@return boolean ok false if it is still open
local function leave(project, current_tab)
  if not save(project, current_tab) then
    return false
  end
  run("leave", project)

  -- The files are wiped, so that they don't end up in the session of another project
  local files = get_files_to_close(project)
  vim.iter(project.tabs):each(close_tab)
  if #vim.api.nvim_list_tabpages() == 1 then
    vim.cmd("silent! argglobal | silent! %argdelete")
  end
  Snacks.bufdelete({
    filter = function(buf)
      return vim.list_contains(files, buf)
    end,
    force = true,
    wipe = true,
  })
  return true
end

---The session of the project in the current directory. Found like persistence does.
---@return string
local function find_session()
  local persistence = require("persistence")
  local path = persistence.current()
  return vim.fn.filereadable(path) == 1 and path or persistence.current({ branch = false })
end

---Loads a session into the current tab, which has to be empty and in the directory of the project.
---Further tabs are opened after it. Unlike with `:source`, other tabs stay open.
---@param path string
---@return boolean loaded false if there was no session, or if it is damaged
local function load(path)
  if vim.fn.filereadable(path) == 0 then
    return false
  end

  local first = vim.api.nvim_tabpage_get_number(0)
  local alone = #vim.api.nvim_list_tabpages() == 1
  local lines = {}
  for _, line in ipairs(vim.fn.readfile(path)) do
    local selected = line:match("^tabnext (%d+)$")
    if line == "tabrewind" then
      line = "tabnext " .. first
    elseif selected then
      line = "tabnext " .. (first + tonumber(selected) - 1)
    end
    local closes_others = line == "silent only" or line == "silent tabonly"
    -- The argument list is shared with the other projects
    local changes_args = line == "%argdel" or vim.startswith(line, "$argadd ")
    if not closes_others and not vim.startswith(line, "cd ") and (alone or not changes_args) then
      table.insert(lines, line)
    end
  end

  local copy = vim.fn.tempname()
  vim.fn.writefile(lines, copy)
  fire("LoadPre")
  vim.cmd("silent! source " .. vim.fn.fnameescape(copy))
  vim.v.this_session = path
  fire("LoadPost")
  vim.fn.delete(copy)

  if vim.g.SessionLoad == 1 then
    -- The end of the session file, which unsets this, was never reached
    vim.g.SessionLoad = nil
    notify_error("The session is damaged and was only partly restored")
    return false
  end
  return true
end

---A tab that shows files of the project, preferably the current one.
---@param dir string
---@return integer?
local function find_open_tab(dir)
  local tabs = get_project(dir).tabs
  table.sort(tabs, function(a, b)
    local current = vim.api.nvim_get_current_tabpage()
    return a == current and b ~= current
  end)
  return vim.iter(tabs):find(function(tab)
    return vim.iter(vim.api.nvim_tabpage_list_wins(tab)):any(function(win)
      local buf = vim.api.nvim_win_get_buf(win)
      return is_file(buf) and vim.api.nvim_buf_get_name(buf) ~= ""
    end)
  end)
end

---@class projects.OpenOpts
---@field new_tab? boolean keep the current tab, and open the project in a new one
---@field session? string the session of the project by default

---Opens a project with its session in place of the current tab. Opens the file picker if it has none.
---The project of the current tab is saved and closed if it has no other tabs.
---Goes to the tab of the project instead if it is already open.
---@param dir string
---@param opts? projects.OpenOpts
function M.open(dir, opts)
  opts = opts or {}
  if vim.fn.isdirectory(dir) == 0 then
    notify_error("The directory is gone: " .. dir)
    return
  end
  dir = vim.uv.fs_realpath(dir) or dir -- like getcwd()

  local open_tab = find_open_tab(dir)
  if open_tab then
    vim.api.nvim_set_current_tabpage(open_tab)
    return
  end

  local old_tab = vim.api.nvim_get_current_tabpage()
  local old_project = get_project(get_project_dir(old_tab))
  local leaving = not opts.new_tab and #old_project.tabs == 1
  if leaving and not resolve_unsaved(old_project) then
    return
  end

  -- Opened first, since Neovim can't close its last tab
  local tab = open_empty_tab()
  if leaving and not leave(old_project, old_tab) then
    close_tab(tab)
    if vim.api.nvim_tabpage_is_valid(old_tab) then
      vim.api.nvim_set_current_tabpage(old_tab)
    end
    return
  elseif not opts.new_tab then
    close_tab(old_tab)
  end

  if #vim.api.nvim_list_tabpages() == 1 then
    -- Unlike vim.fn.chdir(), this always changes the global directory
    vim.api.nvim_set_current_dir(dir)
  else
    vim.t.project = dir
    vim.fn.chdir(dir, "tabpage")
  end
  buffer_projects[vim.api.nvim_get_current_buf()] = vim.t.project or false

  local loaded = load(opts.session or find_session())
  run("enter", get_project(dir))
  if not loaded then
    Snacks.picker.files()
  end
end

---Opens the project whose session was last saved in place of the current tab.
function M.restore_last()
  local session = require("persistence").last()
  local cd = session
    and vim.iter(vim.fn.readfile(session)):find(function(line)
      return vim.startswith(line, "cd ")
    end)
  if not cd then
    vim.notify("There is no session to restore", vim.log.levels.WARN, { title = "Projects" })
    return
  end
  M.open(vim.fn.expand(cd:sub(4)), { session = session })
end

---Saves every open project to its own session.
local function save_all()
  local current_tab = vim.api.nvim_get_current_tabpage()
  local current_dir = get_project_dir(current_tab)
  local dirs = vim.iter(vim.api.nvim_list_tabpages()):map(get_project_dir):unique():totable()

  local tab = open_empty_tab()
  for _, dir in ipairs(dirs) do
    if dir ~= current_dir then
      local _, session = save(get_project(dir, tab), current_tab)
      if session then
        -- Persistence compares whole seconds, and the current project should be the last one
        local time = os.time() - 1
        vim.uv.fs_utime(session, time, time)
      end
    end
  end
  save(get_project(current_dir, tab), current_tab)
  close_tab(tab)
end

---Lets a session of all projects, like the one for `:restart`, remember what belongs to which.
local function remember_projects()
  local projects = vim.tbl_map(function(tab)
    return vim.t[tab].project or false
  end, vim.api.nvim_list_tabpages())
  if not vim.iter(projects):any(function(project)
    return project
  end) then
    return
  end

  local files = {}
  for buf, project in pairs(buffer_projects) do
    if project and vim.api.nvim_buf_is_valid(buf) and is_file(buf) then
      files[vim.api.nvim_buf_get_name(buf)] = project
    end
  end
  -- Stored by :mksession, since 'sessionoptions' contains "globals"
  vim.g.ProjectTabs = vim.json.encode({ tabs = projects, files = files })
end

local function restore_projects()
  local ok, saved = pcall(vim.json.decode, vim.g.ProjectTabs or "")
  vim.g.ProjectTabs = nil
  if not ok then
    return
  end
  for number, tab in ipairs(vim.api.nvim_list_tabpages()) do
    vim.t[tab].project = saved.tabs[number] or nil
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    buffer_projects[buf] = saved.files[vim.api.nvim_buf_get_name(buf)] or false
  end
end

---Saves every project on exit, instead of persistence, which would save all tabs to one session.
function M.save_on_exit()
  require("persistence").stop()
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("projects_exit", { clear = true }),
    desc = "Save the sessions of all open projects",
    callback = save_all,
  })
end

function M.setup()
  local group = vim.api.nvim_create_augroup("projects", { clear = true })
  local previous_project

  vim.api.nvim_create_autocmd("SessionWritePre", {
    group = group,
    desc = "Prepare the projects for :mksession",
    callback = function()
      remember_projects()
      before_save()
    end,
  })

  vim.api.nvim_create_autocmd("SessionWritePost", {
    group = group,
    desc = "Undo the preparations for :mksession",
    callback = after_save,
  })

  vim.api.nvim_create_autocmd("SessionLoadPost", {
    group = group,
    desc = "Restore which project the tabs belong to",
    callback = restore_projects,
  })

  vim.api.nvim_create_autocmd("TabLeave", {
    group = group,
    desc = "Remember which project a new tab is opened from",
    callback = function()
      previous_project = vim.t.project
    end,
  })

  -- Unlike TabNewEntered, this comes before the file of the tab is added
  vim.api.nvim_create_autocmd("TabNew", {
    group = group,
    desc = "Add new tabs to the project they are opened from",
    callback = function()
      vim.t.project = previous_project
    end,
  })

  vim.api.nvim_create_autocmd("BufAdd", {
    group = group,
    desc = "Remember which project a buffer belongs to",
    callback = function(args)
      buffer_projects[args.buf] = vim.t.project or false
    end,
  })

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    desc = "Forget wiped buffers",
    callback = function(args)
      buffer_projects[args.buf] = nil
    end,
  })
end

return M
