local M = {}

function M.check()
  vim.health.start("jar-uri.nvim")
  if vim.fn.has("nvim-0.13") == 1 then
    vim.health.ok("Neovim " .. tostring(vim.version()))
  else
    vim.health.error("Neovim 0.13 or newer is required")
  end
  if vim.fn.executable("unzip") == 1 then
    vim.health.ok("`unzip` found")
  else
    vim.health.error("`unzip` not found in PATH")
  end
end

return M
