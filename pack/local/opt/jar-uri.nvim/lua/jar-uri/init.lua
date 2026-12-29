-- Open files inside jars, read-only.
--
-- Language servers such as kotlin-lsp send go-to-definition into library
-- sources as a location inside a jar. Neovim has no reader for that and shows
-- an empty buffer, so the entry is extracted with unzip.
local M = {}

--- Split a buffer name into the jar's path and the entry inside it. Accepts
--- jar:file:///…/lib.jar!/pkg/File.kt and plain …/lib.jar!/pkg/File.kt.
---@param name string
---@return string? jar
---@return string? entry
function M.parse(name)
  -- Neovim may treat jar:file:///… as relative and prefix the cwd, so cut at the scheme
  local uri = name:match("jar:(.*)$")
  if uri then
    -- Only URIs are percent-encoded, in a plain path % is literal
    name = vim.uri.decode(uri:match("^file:(.*)$") or uri)
  end
  local jar, entry = name:match("^(.-%.jar)!/?(.+)$")
  if not jar then
    return
  end
  return (jar:gsub("^/+", "/")), entry
end

--- Fill a buffer with the jar entry its name points to.
---@param buf integer
---@param name string
function M.read(buf, name)
  local jar, entry = M.parse(name)
  if not jar or not entry then
    return
  end
  if vim.fn.executable("unzip") == 0 then
    vim.notify("jar-uri: `unzip` not found in PATH", vim.log.levels.ERROR)
    return
  end

  -- unzip matches entry names as globs
  local pattern = entry:gsub("[%[%]*?\\]", "\\%0")
  -- Blocks on purpose: go-to-definition moves the cursor to its target as soon as
  -- BufReadCmd returns, so the lines must be in the buffer by then
  local result = vim.system({ "unzip", "-p", jar, pattern }, { text = true }):wait()
  -- 1 is a warning, the entry was still extracted
  if result.code > 1 then
    vim.notify(("jar-uri: could not read %s from %s: %s"):format(entry, jar, result.stderr), vim.log.levels.ERROR)
    return
  end

  local lines = vim.split(result.stdout, "\n", { plain = true })
  if lines[#lines] == "" then
    table.remove(lines)
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = vim.filetype.match({ filename = entry, buf = buf }) or ""
end

return M
