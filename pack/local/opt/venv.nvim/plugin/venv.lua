if vim.g.loaded_venv then
  return
end
vim.g.loaded_venv = true

local group = vim.api.nvim_create_augroup("venv", { clear = true })

vim.api.nvim_create_autocmd("SessionLoadPost", {
  group = group,
  desc = "Activate the venv saved in the session",
  callback = function()
    require("venv").restore()
  end,
})

vim.api.nvim_create_autocmd("LspAttach", {
  group = group,
  desc = "Point language servers that were starting during activation at the venv",
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if client then
      require("venv").update_client(client)
    end
  end,
})
