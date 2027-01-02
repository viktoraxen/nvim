local M = {}

function M.blend(c1, c2, alpha)
  if not c1 or not c2 then
    return nil
  end
  local r1, g1, b1 = bit.rshift(c1, 16), bit.band(bit.rshift(c1, 8), 0xFF), bit.band(c1, 0xFF)
  local r2, g2, b2 = bit.rshift(c2, 16), bit.band(bit.rshift(c2, 8), 0xFF), bit.band(c2, 0xFF)
  return string.format(
    "#%02x%02x%02x",
    math.floor(r1 * alpha + r2 * (1 - alpha)),
    math.floor(g1 * alpha + g2 * (1 - alpha)),
    math.floor(b1 * alpha + b2 * (1 - alpha))
  )
end

local set_fns = {}
local link_fns = {}

---Get the global definition of a group, with links followed
function M.get(group)
  -- Not `link = false`, since that also follows the 'winhighlight' of the current window. The dashboard
  -- maps `NormalFloat` to `Normal` for example, which would end up in every group based on it.
  local def = vim.api.nvim_get_hl(0, { name = group })
  local seen = {}
  while def.link and not seen[def.link] do
    seen[def.link] = true
    def = vim.api.nvim_get_hl(0, { name = def.link })
  end
  return def
end

function M.fg(group)
  return function()
    return M.get(group).fg
  end
end

function M.bg(group)
  return function()
    return M.get(group).bg
  end
end

function M.lighten(group, alpha)
  return function()
    return M.blend(M.get(group).bg, 0xffffff, alpha)
  end
end

function M.darken(group, alpha)
  return function()
    return M.blend(M.get(group).bg, 0x000000, alpha)
  end
end

function M.set(groups)
  for name, opts in pairs(groups) do
    set_fns[name] = opts
  end
  vim.schedule(M.apply)
end

function M.link(groups)
  for name, target in pairs(groups) do
    link_fns[name] = target
  end
  vim.schedule(M.apply)
end

local function resolve(val)
  if type(val) == "function" then
    return val()
  end
  return val
end

local function apply_once()
  for name, opts in pairs(set_fns) do
    local resolved = {}
    for k, v in pairs(opts) do
      resolved[k] = resolve(v)
    end
    vim.api.nvim_set_hl(0, name, resolved)
  end

  for name, target in pairs(link_fns) do
    vim.api.nvim_set_hl(0, name, { link = target })
  end
end

function M.apply()
  -- Groups can be based on each other and are set in random order, so the second pass picks up
  -- the ones that were read before they were set
  apply_once()
  apply_once()
end

return M
