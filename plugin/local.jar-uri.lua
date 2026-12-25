-- Local plugin: commit changes in ~/repo/jar-uri.nvim, then :lua vim.pack.update({ "jar-uri.nvim" })
-- Not scheduled, so that `nvim jar:file:///…` works from the command line
vim.pack.add({ "file://" .. vim.fn.expand("~/repo/jar-uri.nvim") })
