-- Everything this plugin needs from snacks.gh, in one place.
--
-- snacks.gh has no documented Lua API beyond `Snacks.gh.api` being a field,
-- so every touchpoint is feature-detected here and degrades with a message
-- pointing at `:checkhealth gh-review` instead of throwing. Posting comments
-- and checking PRs out don't go through snacks.gh at all, see `graphql` and
-- `gh`.
local util = require("gh-review.util")

local M = {}

local HEALTH = " (see :checkhealth gh-review)"

---@param name string
local function missing(name)
  util.error(("snacks.gh: `%s` not found%s"):format(name, HEALTH))
end

---@return table?
local function api()
  local ok, Api = pcall(function()
    return Snacks.gh.api
  end)
  return ok and type(Api) == "table" and Api or nil
end

---@return table?
local function actions()
  local ok, Actions = pcall(require, "snacks.gh.actions")
  return ok and type(Actions) == "table" and type(Actions.actions) == "table" and Actions or nil
end

--- `owner/name` of a GitHub URL.
---@param url string
---@return string?
function M.repo_of(url)
  return url:match("^https?://[^/]+/([^/]+/[^/]+)")
end

--- Run gh and return its stdout.
---@async
---@param args string[]
---@param opts? {cwd?: string, stdin?: string}
---@return string
function M.gh(args, opts)
  return util.system(vim.list_extend({ "gh" }, args), opts)
end

--- Run a GitHub GraphQL query and return its data.
---@async
---@param query string
---@param variables table
---@return table
function M.graphql(query, variables)
  local input = vim.json.encode({ query = query, variables = variables })
  local out = M.gh({ "api", "graphql", "--input", "-" }, { stdin = input })
  local ok, res = pcall(vim.json.decode, out)
  if not ok or type(res) ~= "table" then
    error("Unexpected response from GitHub", 0)
  end
  if res.errors and #res.errors > 0 then
    error(res.errors[1].message or vim.inspect(res.errors), 0)
  end
  return res.data or {}
end

-- snacks.gh never calls back when a fetch fails, so give up after this long
local FETCH_TIMEOUT = 30 * 1000

---@type table<string, vim.async.Task<snacks.picker.gh.Item>>
local inflight = {}

---@async
---@param ref gh_review.Ref
---@param force? boolean
---@return snacks.picker.gh.Item?
local function view(ref, force)
  local Api = api()
  if not Api or type(Api.view) ~= "function" then
    error("snacks.gh: `api.view` not found" .. HEALTH, 0)
  end
  return vim.async.await(function(done)
    Api.view(done, { type = "pr", repo = ref.repo, number = ref.number }, { force = force })
  end)
end

--- Fetch a PR item (incl. headRefOid, baseRefName, reviews and pendingReview)
--- through snacks.gh, so it shares snacks' cache and refresh. Callers asking
--- while a fetch of the same PR is running share it.
---@async
---@param ref gh_review.Ref
---@param force? boolean bypass the snacks.gh cache
---@return snacks.picker.gh.Item
function M.get_pr(ref, force)
  local key = ("%s#%d"):format(ref.repo, ref.number)
  local task = inflight[key]
  if not task then
    -- detached: it belongs to every caller waiting for it, not just the first
    task = vim.async
      .run(function()
        return vim.async.timeout(FETCH_TIMEOUT, vim.async.run(view, ref, force))
      end)
      :detach()
    inflight[key] = task
    task:on_complete(function()
      inflight[key] = nil
    end)
  end
  local item = util.wrap_error(("Could not load PR #%d:"):format(ref.number), vim.async.await, task)
  vim.async.await(vim.schedule)
  if not item then
    error(("Could not load PR #%d"):format(ref.number), 0)
  end
  return item
end

--- The PR of the checked-out branch.
---@async
---@param cwd string
---@return gh_review.Ref
function M.current_pr(cwd)
  local found, out = pcall(M.gh, { "pr", "view", "--json", "number,url" }, { cwd = cwd })
  if not found then
    error("No pull request found for the current branch", 0)
  end
  local ok, data = pcall(vim.json.decode, out)
  local repo = ok and type(data) == "table" and data.url and M.repo_of(data.url)
  if not repo then
    error("Could not read the pull request of the current branch", 0)
  end
  return { repo = repo, number = data.number }
end

--- Tell snacks.gh a PR changed, so its cache and gh:// buffers update.
---@param item snacks.picker.gh.Item
function M.refresh(item)
  local Api = api()
  if Api and type(Api.refresh) == "function" then
    Api.refresh(item)
  end
end

--- Call `fn(item)` after snacks.gh refreshes a PR, which it does after each of
--- its actions (start/submit review, …).
---@param fn fun(item: snacks.picker.gh.Item)
function M.on_refresh(fn)
  local Api = api()
  if not Api or type(Api.refresh) ~= "function" then
    return util.warn("snacks.gh: `api.refresh` not found, review comments won't update after actions" .. HEALTH)
  end
  if Api._gh_review_refresh then -- wrap once, even if setup runs again
    return
  end
  local refresh = Api.refresh
  Api._gh_review_refresh = refresh
  Api.refresh = function(item, ...)
    refresh(item, ...)
    pcall(fn, item)
  end
end

--- Run a snacks.gh action by name on a PR, falling back to the actions picker.
---@param name string
---@param item snacks.picker.gh.Item
---@param win? integer window the action was started from
function M.run_action(name, item, win)
  local Actions = actions()
  local action = Actions and Actions.actions[name]
  if type(action) == "table" and type(action.action) == "function" then
    return action.action(item, { items = { item }, main = win })
  end
  missing("actions." .. name)
  if Snacks.picker.gh_actions then
    Snacks.picker.gh_actions({ type = "pr", repo = item.repo, number = item.number })
  end
end

--- Add an entry to the snacks.gh actions menu (<cr> on a PR in pickers and gh:// buffers).
---@param name string
---@param spec table
function M.add_action(name, spec)
  local Actions = actions()
  if not Actions or not pcall(function()
    Actions.actions[name] = spec
  end) then
    util.warn("snacks.gh: could not add the `" .. name .. "` action" .. HEALTH)
  end
end

--- Health of every touchpoint: {ok, msg}.
---@return {ok: boolean, msg: string}[]
function M.check()
  local res = {}
  local function check(ok, msg)
    res[#res + 1] = { ok = ok and true or false, msg = msg }
  end
  local Api = api()
  check(Api, "Snacks.gh.api")
  for _, fn in ipairs({ "view", "refresh" }) do
    check(Api and type(Api[fn]) == "function", "Snacks.gh.api." .. fn)
  end
  local Actions = actions()
  check(Actions, "require('snacks.gh.actions').actions")
  for _, name in ipairs({
    "gh_start_review",
    "gh_submit_review",
    "gh_approve",
    "gh_request_changes",
    "gh_review",
    "gh_actions",
  }) do
    local a = Actions and Actions.actions[name]
    check(type(a) == "table" and type(a.action) == "function", "snacks.gh action " .. name)
  end
  check(type(Snacks) == "table" and Snacks.picker and Snacks.picker.gh_actions, "Snacks.picker.gh_actions")
  return res
end

return M
