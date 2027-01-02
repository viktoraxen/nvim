---Keeps `:terminal` buffers out of sessions, and hides them while another project is open.
---A session only stores their command, which would run again when the buffer is opened.
local M = {}

---Terminals that are unlisted while a session is saved
local unlisted = {}

---@return integer[]
local function listed_terminals()
  return vim.tbl_filter(function(buf)
    return vim.bo[buf].buflisted and vim.bo[buf].buftype == "terminal"
  end, vim.api.nvim_list_bufs())
end

function M.before_save()
  unlisted = listed_terminals()
  for _, buf in ipairs(unlisted) do
    vim.bo[buf].buflisted = false
  end
end

function M.after_save()
  for _, buf in ipairs(unlisted) do
    if vim.api.nvim_buf_is_valid(buf) then
      vim.bo[buf].buflisted = true
    end
  end
  unlisted = {}
end

---Their jobs keep running, and they are listed again when nvim is back in the project.
---@param project projects.Project
function M.leave(project)
  for _, buf in ipairs(listed_terminals()) do
    if project.owns(buf) then
      vim.b[buf].hidden_in_project = project.dir
      vim.bo[buf].buflisted = false
    end
  end
end

---@param project projects.Project
function M.enter(project)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.b[buf].hidden_in_project == project.dir then
      vim.b[buf].hidden_in_project = nil
      vim.bo[buf].buflisted = true
    end
  end
end

return M
