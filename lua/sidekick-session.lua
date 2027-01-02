---Lets sessions remember Sidekick windows.
---`:mksession` can't save them: it only stores the program of a terminal, not its arguments, so
---they came back as a blank zellij. Instead, each Sidekick window shows an empty placeholder buffer
---while the session is saved. When the session is loaded, the agent opens where the placeholder is.
---
---Sidekick has no public way to do this, so this uses its internal modules. Look here first if
---sessions break after an update.
local M = {}

local PREFIX = "sidekick://"

---@type { win: integer, buf: integer, buflisted: boolean }[]
local swapped = {}

local function set_buf(win, buf)
  local eventignore = vim.o.eventignore
  vim.o.eventignore = "all"
  local ok, err = pcall(vim.api.nvim_win_set_buf, win, buf)
  vim.o.eventignore = eventignore
  if not ok then
    error(err, 0)
  end
end

---Shows the agents again.
function M.after_save()
  local items = swapped
  swapped = {}
  for _, item in ipairs(items) do
    if vim.api.nvim_win_is_valid(item.win) and vim.api.nvim_buf_is_valid(item.buf) then
      set_buf(item.win, item.buf)
      vim.bo[item.buf].buflisted = item.buflisted
    end
  end
end

---@param win integer
local function is_placeholder(win)
  return vim.startswith(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win)), PREFIX)
end

local function show_placeholders(terminal_module)
  for _, terminal in pairs(terminal_module.terminals) do
    if terminal:buf_valid() and not terminal:is_float() then
      local buflisted = vim.bo[terminal.buf].buflisted
      for i, win in ipairs(require("sidekick-tabs").wins(terminal)) do
        -- Each window needs its own placeholder, since a session with the same one in two tabs
        -- fails to load with E95
        local suffix = i > 1 and "@" .. i or ""
        local name = PREFIX .. terminal.tool.name .. suffix .. "/" .. terminal.cwd
        -- One can be left over from a session that failed to load
        local old = vim.fn.bufnr("^" .. vim.fn.escape(name, "*?[]{},\\") .. "$")
        if old ~= -1 then
          pcall(vim.api.nvim_buf_delete, old, { force = true })
        end

        local placeholder = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_name(placeholder, name)
        vim.bo[placeholder].bufhidden = "wipe"
        vim.b[placeholder].keep_in_session = true
        table.insert(swapped, { win = win, buf = terminal.buf, buflisted = buflisted })
        set_buf(win, placeholder)
      end
    end
    -- Listed buffers are saved even if they are hidden
    if terminal:buf_valid() then
      vim.bo[terminal.buf].buflisted = false
    end
  end
end

---Shows placeholders in the Sidekick windows.
function M.before_save()
  M.after_save()

  local loaded, terminal_module = pcall(require, "sidekick.cli.terminal")
  if not loaded then
    return
  end

  local ok, err = pcall(show_placeholders, terminal_module)
  if not ok then
    -- Sidekick's internals have changed. Without its windows the rest can still be saved.
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.w[win].sidekick_session_id and not is_placeholder(win) then
        pcall(vim.api.nvim_win_close, win, true)
      end
    end
    error("Could not save the Sidekick windows: " .. err, 0)
  end
end

---Closes the agents' terminals. The agents keep running in zellij.
function M.leave()
  local ok, terminal_module = pcall(require, "sidekick.cli.terminal")
  if not ok then
    return
  end
  for _, terminal in ipairs(vim.tbl_values(terminal_module.terminals)) do
    if terminal.mux_backend then
      terminal:close()
    end
  end
end

---Opens the agent in `win`, attaching to its zellij session if it is still running.
local function attach(win, name, cwd)
  local Config = require("sidekick.config")
  local Session = require("sidekick.cli.session")
  local State = require("sidekick.cli.state")
  local Terminal = require("sidekick.cli.terminal")

  Session.setup()
  if not Config.tools()[name] then
    error("Unknown Sidekick tool: " .. name)
  end

  local session = Session.new({ tool = name, cwd = cwd })
  session = Terminal.get("terminal: " .. session.sid) or session

  -- Sidekick always opens a new split, so make it use the restored window instead
  local open_win = Terminal.open_win
  Terminal.open_win = function(self)
    if not self.buf then
      return
    end
    vim.api.nvim_win_set_buf(win, self.buf)
    self.win = win
    local vertical = self.opts.layout == "top" or self.opts.layout == "bottom"
    vim.wo[win][vertical and "winfixheight" or "winfixwidth"] = true
    vim.w[win].sidekick_cli = self.tool
    vim.w[win].sidekick_session_id = self.id
    self:wo()
  end

  local focus = vim.api.nvim_get_current_win() == win
  -- A terminal has one window per tab, so this has to run in the tab of `win`
  local ok, result = pcall(vim.api.nvim_win_call, win, function()
    local terminal = State.get_state(session).terminal
    -- Loading a session can reuse the window that the agent is already in
    if terminal and terminal.win ~= win then
      terminal:hide()
    end
    return State.attach(State.get_state(session), { show = true, focus = false })
  end)
  Terminal.open_win = open_win
  if not ok then
    error(result, 0)
  end
  if focus and result.terminal then
    result.terminal:focus()
  end
end

---Sessions saved before the placeholders existed can list zellij terminals. Opening one of those
---buffers starts a blank zellij.
local function delete_stale_terminals()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if not vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_name(buf):match("^term://.*/zellij$") then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end
end

---Replaces the placeholders in a loaded session with the agents.
local function restore()
  delete_stale_terminals()

  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) and is_placeholder(win) then
      local placeholder = vim.api.nvim_win_get_buf(win)
      local name, cwd = vim.api.nvim_buf_get_name(placeholder):match("^" .. PREFIX .. "([^/@]+)@?%d*/(.+)$")
      local ok, err = true, nil

      if name and vim.fn.isdirectory(cwd) == 1 then
        ok, err = pcall(attach, win, name, cwd)
      end
      if not ok then
        vim.notify("Could not restore the window: " .. tostring(err), vim.log.levels.ERROR, { title = "Sidekick" })
      end
      -- Also closes the window if the agent could not be opened in it
      if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == placeholder then
        pcall(vim.api.nvim_win_close, win, true)
      end
      if vim.api.nvim_buf_is_valid(placeholder) then
        pcall(vim.api.nvim_buf_delete, placeholder, { force = true })
      end
    end
  end
end

function M.setup()
  local group = vim.api.nvim_create_augroup("sidekick_session", { clear = true })

  vim.api.nvim_create_autocmd("SessionLoadPost", {
    group = group,
    desc = "Reopen Sidekick windows where they were",
    -- Scheduled so that the session is fully loaded and Sidekick is set up
    callback = vim.schedule_wrap(restore),
  })
end

return M
