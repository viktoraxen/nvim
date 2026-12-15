-- kotlin-lsp sends go-to-definition into library sources as a location inside a jar,
-- e.g. jar:file:///…/lib-sources.jar!/pkg/File.kt (or a plain …/lib-sources.jar!/pkg/File.kt).
-- Neovim has no reader for that and shows an empty buffer, so extract the entry with unzip.
local function read_jar_entry(ev)
  -- Neovim may treat jar:file:///… as relative and prefix the cwd, so cut at the scheme.
  local name = vim.uri_decode(ev.match)
  name = name:match("jar:(.*)$") or name
  name = name:match("^file:(.*)$") or name
  local jar, entry = name:match("^(.-%.jar)!/?(.+)$")
  if not jar then
    return
  end
  jar = jar:gsub("^/+", "/")

  local result = vim.system({ "unzip", "-p", jar, entry }, { text = true }):wait()
  local buf = ev.buf
  if result.code ~= 0 then
    vim.notify(("Could not read %s from %s: %s"):format(entry, jar, result.stderr), vim.log.levels.ERROR)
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

vim.api.nvim_create_autocmd("BufReadCmd", {
  group = vim.api.nvim_create_augroup("jar_uri", { clear = true }),
  pattern = { "jar:*", "*.jar!/*" },
  desc = "Open files inside jars (kotlin-lsp library sources)",
  callback = read_jar_entry,
})
