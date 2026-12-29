-- Open files inside jars, read-only.
--
-- Language servers such as kotlin-lsp send go-to-definition into library
-- sources as a location inside a jar. Neovim has no reader for that and shows
-- an empty buffer, so the entry is extracted with unzip. Libraries without a
-- sources jar give a compiled .class instead, which the server decompiles.
local M = {}

---Split a buffer name into the jar's path and the entry inside it. Accepts
---jar:file:///…/lib.jar!/pkg/File.kt and plain …/lib.jar!/pkg/File.kt.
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

---Read an entry as text with unzip.
---@param jar string
---@param entry string
---@return string? text
---@return string? err
local function unzip(jar, entry)
  if vim.fn.executable("unzip") == 0 then
    return nil, "`unzip` not found in PATH"
  end
  -- unzip matches entry names as globs
  local pattern = entry:gsub("[%[%]*?\\]", "\\%0")
  local result = vim.system({ "unzip", "-p", jar, pattern }, { text = true }):wait()
  -- 1 is a warning, the entry was still extracted
  if result.code > 1 or result.signal ~= 0 then
    local message = vim.trim(result.stderr or "")
    return nil,
      message ~= "" and message or ("unzip failed with exit code %d, signal %d"):format(result.code, result.signal)
  end
  return result.stdout
end

---Decompile a .class with the `decompile` command of a running language
---server (kotlin-lsp). Its definition ranges refer to this text.
---@param uri string
---@return string? text
---@return string? err
---@return string? language
local function decompile(uri)
  local err = "no running language server can decompile it"
  for _, client in ipairs(vim.lsp.get_clients()) do
    local commands = vim.tbl_get(client, "server_capabilities", "executeCommandProvider", "commands") or {}
    if vim.list_contains(commands, "decompile") then
      local params = { command = "decompile", arguments = { uri } }
      local response, request_err = client:request_sync("workspace/executeCommand", params, 10000)
      local result = response and response.result
      if type(result) == "table" and result.code then
        return result.code, nil, result.language
      end
      err = request_err or vim.tbl_get(response or {}, "err", "message") or "the language server returned nothing"
    end
  end
  return nil, err
end

---Fill a buffer with the jar entry its name points to.
---@param buf integer
---@param name string
function M.read(buf, name)
  local jar, entry = M.parse(name)
  if not jar or not entry then
    return
  end

  -- Blocks on purpose: go-to-definition moves the cursor to its target as soon as
  -- BufReadCmd returns, so the lines must be in the buffer by then
  local text, err, language
  if entry:match("%.class$") then
    text, err, language = decompile(name:match("jar:///.*$") or ("jar://%s!/%s"):format(jar, entry))
  else
    text, err = unzip(jar, entry)
  end
  if not text then
    vim.notify(("Could not read %s from %s: %s"):format(entry, jar, err), vim.log.levels.ERROR, { title = "jar-uri" })
    return
  end

  local lines = vim.split(text, "\n", { plain = true })
  if lines[#lines] == "" then
    table.remove(lines)
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = language or vim.filetype.match({ filename = entry, buf = buf }) or ""
end

return M
