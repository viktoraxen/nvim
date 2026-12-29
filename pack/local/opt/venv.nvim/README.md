# venv.nvim

Find the Python virtual environments below the working directory, pick one with
[snacks.nvim](https://github.com/folke/snacks.nvim), and activate it for the
running Neovim.

Any directory with a `pyvenv.cfg` is found, whatever its name. Activating one:

- sets `VIRTUAL_ENV` and `PATH`, and unsets `PYTHONHOME`, for everything
  started from Neovim afterwards: terminals, formatters, nvim-dap-python, …
- updates `python.pythonPath` in running pyright and basedpyright clients

Terminals that are already open keep their environment.

## Requirements

- Neovim 0.13+ on Linux or macOS
- [snacks.nvim](https://github.com/folke/snacks.nvim)
- `find`

Run `:checkhealth venv` to verify.

## Setup

`setup()` is only needed to change the defaults:

```lua
require("venv").setup({
  max_depth = 5, -- how many directories down to look for venvs
  exclude = { ".git", "node_modules", "site-packages", "__pycache__" },
  lsp = { "pyright", "basedpyright" },
})
```

No keymaps are set. Example:

```lua
vim.keymap.set("n", "<leader>sv", function() require("venv").pick() end, { desc = "Python venvs" })
```

## Sessions

The activated venv is saved in sessions, and activated again when the session
is loaded, if `sessionoptions` contains `globals`:

```lua
vim.opt.sessionoptions:append("globals")
```

It works with `:mksession` and plugins built on it, such as persistence.nvim. A
saved venv is ignored if it no longer exists.

## API

| Function | |
|---|---|
| `pick()` | Pick a venv below the working directory and activate it |
| `activate(path, opts?)` | Activate the venv in `path`. `silent = true` skips the notification, `save = false` keeps it out of sessions |
| `deactivate()` | Deactivate the active venv and forget the picked one |
| `is_picked()` | Whether the active venv was picked for the project in the working directory |
