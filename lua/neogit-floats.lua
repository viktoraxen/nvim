---Neogit has three kinds of floats, each with its own hardcoded position and border.
---This gives them all the same look as which-key: bottom right corner, solid border, `NormalFloat`.
---Its finder gets the look of `vim.ui.select` instead.
local M = {}

local hl = require("highlight-utils")

local MAX_SIZE = 0.8
local MIN_WIDTH = 35

---@param win integer
---@param width integer
---@param height integer
local function place(win, width, height)
  -- The solid border adds a cell on each side
  local max_width = math.floor(vim.o.columns * MAX_SIZE) - 2
  local max_height = math.floor(vim.o.lines * MAX_SIZE) - 2

  vim.api.nvim_win_set_config(win, {
    relative = "editor",
    anchor = "SE",
    -- Same gap to the edges as which-key, which leaves room for the statusline
    row = vim.o.lines - vim.o.cmdheight - 1,
    col = vim.o.columns - 1,
    width = math.max(1, math.min(math.max(width, MIN_WIDTH), max_width)),
    height = math.max(1, math.min(height, max_height)),
    border = "solid",
  })
end

---@param win integer?
---@return boolean
local function is_float(win)
  return win ~= nil and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative ~= ""
end

---Resize a keybinding popup to its content
---@param buf integer
local function fit(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end

  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if is_float(win) then
      -- One column for the statuscolumn and one to balance it on the right
      -- One extra row since Neogit resizes to that when opening, so the height stays put on rerenders
      place(win, width + 2, #lines + 1)
    end
  end
end

---Make Neogit's finder look like `vim.ui.select`, instead of a bar at the bottom of the screen.
---Neogit's own confirm logic is kept, since `vim.ui.select` has no multiselect and can't return what
---was typed, like `HEAD~3`.
local function setup_finder()
  local Finder = require("neogit.lib.finder")
  local picker = require("snacks.picker")
  local find = Finder.find

  ---@diagnostic disable-next-line: duplicate-set-field
  function Finder:find(on_select)
    local pick = picker.pick
    local title = self.opts.prompt_prefix:gsub("^%l", string.upper)

    -- The layout is hardcoded in `find`, so change it on the way to snacks
    picker.pick = function(_, opts)
      picker.pick = pick

      for _, item in ipairs(opts.items) do
        item.item = item.text
      end

      opts.title = title
      opts.prompt = nil
      opts.format = picker.format.ui_select({})
      opts.main = { current = true }
      -- Not `source = "select"`, since snacks would then refuse to open a second finder from the first
      opts.layout = { preset = "select" }

      return pick(opts)
    end

    local ok, err = pcall(find, self, on_select)
    picker.pick = pick

    if not ok then
      error(err, 0)
    end
  end

  Finder.find_async = require("neogit.lib.async").wrap(Finder.find, 2)
end

function M.setup()
  -- Colors instead of links, since Neogit links `NormalFloat` to these in the window's own namespace
  hl.set({
    NeogitNormalFloat = { fg = hl.fg("NormalFloat"), bg = hl.bg("NormalFloat") },
    NeogitFloatBorder = { fg = hl.fg("FloatBorder"), bg = hl.bg("NormalFloat") },
  })

  setup_finder()

  local Buffer = require("neogit.lib.buffer")
  local show = Buffer.show

  ---@diagnostic disable-next-line: duplicate-set-field
  function Buffer:show()
    local win = show(self)

    if is_float(win) then
      place(win, math.floor(vim.o.columns * 0.5), math.floor(vim.o.lines * 0.4))
    end

    return win
  end

  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("neogit_floats", { clear = true }),
    desc = "Fit Neogit popups to their content",
    pattern = "NeogitPopup",
    callback = function(ev)
      -- Toggling switches and setting options rerenders the popup, possibly wider
      vim.api.nvim_buf_attach(ev.buf, false, {
        on_lines = function()
          vim.schedule(function()
            fit(ev.buf)
          end)
        end,
      })
    end,
  })
end

return M
