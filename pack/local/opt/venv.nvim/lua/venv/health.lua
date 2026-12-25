local M = {}

function M.check()
  vim.health.start("venv.nvim")
  if vim.fn.has("nvim-0.11") == 1 then
    vim.health.ok("Neovim " .. tostring(vim.version()))
  else
    vim.health.error("Neovim 0.11 or newer is required")
  end
  if vim.fn.executable("find") == 1 then
    vim.health.ok("`find` found")
  else
    vim.health.error("`find` not found in PATH")
  end
  if pcall(require, "snacks.picker") then
    vim.health.ok("snacks.nvim found")
  else
    vim.health.error("snacks.nvim not found")
  end
  vim.health.info("Active venv: " .. (vim.env.VIRTUAL_ENV or "none"))
end

return M
