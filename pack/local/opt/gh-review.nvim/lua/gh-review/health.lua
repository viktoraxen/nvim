local M = {}

---@param results {ok: boolean, msg: string}[]
local function report(results)
  for _, r in ipairs(results) do
    if r.ok then
      vim.health.ok(r.msg)
    else
      vim.health.error(r.msg .. " not found")
    end
  end
end

function M.check()
  vim.health.start("gh-review.nvim")
  if vim.fn.has("nvim-0.13") == 1 then
    vim.health.ok("Neovim " .. tostring(vim.version()))
  else
    vim.health.error("Neovim 0.13 or newer is required")
  end
  for _, exe in ipairs({ "gh", "git" }) do
    if vim.fn.executable(exe) == 1 then
      vim.health.ok(("`%s` found"):format(exe))
    else
      vim.health.error(("`%s` not found in PATH"):format(exe))
    end
  end
  if vim.fn.executable("gh") == 1 then
    -- Blocks on purpose: `:checkhealth` collects the report when check() returns
    local res = vim.system({ "gh", "auth", "status" }, { text = true }):wait(5000)
    if res.code == 0 then
      vim.health.ok("`gh` is logged in")
    else
      vim.health.error("`gh auth status` failed: run `gh auth login`")
    end
  end

  vim.health.start("gh-review.nvim: codediff.nvim")
  report(require("gh-review.codediff").check())

  vim.health.start("gh-review.nvim: snacks.gh")
  if type(Snacks) ~= "table" then
    return vim.health.error("snacks.nvim is not set up")
  end
  report(require("gh-review.snacks").check())
end

return M
