# Neovim config

Personal config for the installed Neovim (see `nvim --version`). There is no need to support older versions.

## Choosing what to build on

When implementing functionality, use the first of these that does the job:

1. **Neovim's own functions**: `vim.api`, `vim.fn`, `vim.fs`, `vim.iter`, `vim.system`, `vim.uv`, `vim.lsp`, `vim.treesitter` and so on. Use the latest available function, never a deprecated one.
2. **Public APIs of installed plugins** that are relevant to the functionality. Public means documented in the plugin's README or help, not its internal modules. Don't add a new plugin without asking.
3. **The standard Lua library, or your own code**, only when neither of the above covers it.

Don't rely on memory for what exists or is deprecated. Check the installed version:

- Runtime: `nvim --headless -u NONE +'lua io.write(vim.env.VIMRUNTIME)' +q`
- Deprecations: `doc/deprecated.txt` in the runtime
- New functions: `doc/news.txt` in the runtime
- Plugins: installed by `vim.pack` in `~/.local/share/nvim/site/pack/core/opt/`, and local ones in `pack/local/opt/`

## Async

Use `vim.async` (`:h lua-async`) whenever it makes sense: external processes, file and network I/O, timers, and chained callbacks. Prefer it to nested callbacks, hand-written coroutines and blocking calls such as `vim.system():wait()`. Plain synchronous code is fine when nothing has to wait.

After awaiting `vim.system` or `vim.uv`, the task resumes in a fast event, where most of `vim.api` and `vim.fn` can't be called. Await `vim.schedule` first:

```lua
vim.async.run(function()
  local result = vim.async.await(3, vim.system, { "git", "status" }, { text = true })
  vim.async.await(vim.schedule)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(result.stdout, "\n"))
end)
```
