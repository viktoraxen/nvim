if vim.g.loaded_jar_uri then
  return
end
vim.g.loaded_jar_uri = true

vim.api.nvim_create_autocmd("BufReadCmd", {
  group = vim.api.nvim_create_augroup("jar_uri", { clear = true }),
  pattern = { "jar:*", "*.jar!/*" },
  desc = "Open files inside jars",
  callback = function(ev)
    require("jar-uri").read(ev.buf, ev.match)
  end,
})
