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
  local ok, Api = pcall(require, "snacks.gh.api")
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

--- Run gh, with `cb(stdout)` on success on the main loop; errors are reported.
---@param args string[]
---@param opts {cwd?: string, stdin?: string, on_error?: fun(err: string)}
---@param cb fun(out: string)
function M.gh(args, opts, cb)
  vim.system(vim.list_extend({ "gh" }, args), { cwd = opts.cwd, stdin = opts.stdin, text = true }, function(res)
    vim.schedule(function()
      if res.code == 0 then
        return cb(res.stdout or "")
      end
      local err = vim.trim(res.stderr or "")
      if opts.on_error then
        return opts.on_error(err)
      end
      util.error(("`gh %s` failed:\n%s"):format(table.concat(args, " "), err))
    end)
  end)
end

--- Run a GitHub GraphQL query; `cb(data)` on success, `on_error(msg)` on failure.
---@param query string
---@param variables table
---@param cb fun(data: table)
---@param on_error fun(msg: string)
function M.graphql(query, variables, cb, on_error)
  local input = vim.json.encode({ query = query, variables = variables })
  M.gh({ "api", "graphql", "--input", "-" }, { stdin = input, on_error = on_error }, function(out)
    local ok, res = pcall(vim.json.decode, out)
    if not ok or type(res) ~= "table" then
      return on_error("Unexpected response from GitHub")
    end
    if res.errors and #res.errors > 0 then
      return on_error(res.errors[1].message or vim.inspect(res.errors))
    end
    cb(res.data or {})
  end)
end

---@type table<string, {time: integer, cbs: fun(item: snacks.picker.gh.Item)[]}>
local inflight = {}
-- snacks.gh never calls back when a fetch fails, so a fetch older than this
-- is presumed failed and a new one is started
local INFLIGHT_TIMEOUT = 20

--- Fetch a PR item (incl. headRefOid, baseRefName, reviews and pendingReview)
--- through snacks.gh, so it shares snacks' cache and refresh. Callers asking
--- while a fetch of the same PR is running share it.
---@param ref gh_review.Ref
---@param cb fun(item: snacks.picker.gh.Item)
---@param force? boolean bypass the snacks.gh cache
function M.get_pr(ref, cb, force)
  local Api = api()
  if not Api or type(Api.view) ~= "function" then
    return missing("api.view")
  end
  local key = ("%s#%d"):format(ref.repo, ref.number)
  local running = inflight[key]
  if running and os.time() - running.time < INFLIGHT_TIMEOUT then
    table.insert(running.cbs, cb)
    return
  end
  running = { time = os.time(), cbs = { cb } }
  inflight[key] = running
  Api.view(function(item)
    vim.schedule(function()
      if inflight[key] == running then
        inflight[key] = nil
      end
      if not item then
        return util.error(("Could not load PR #%d"):format(ref.number))
      end
      for _, fn in ipairs(running.cbs) do
        fn(item)
      end
    end)
  end, { type = "pr", repo = ref.repo, number = ref.number }, { force = force })
end

--- The PR of the checked-out branch.
---@param cwd string
---@param cb fun(ref: gh_review.Ref)
function M.current_pr(cwd, cb)
  M.gh({ "pr", "view", "--json", "number,url" }, {
    cwd = cwd,
    on_error = function()
      util.error("No pull request found for the current branch")
    end,
  }, function(out)
    local ok, data = pcall(vim.json.decode, out)
    local repo = ok and type(data) == "table" and data.url and M.repo_of(data.url)
    if not repo then
      return util.error("Could not read the pull request of the current branch")
    end
    cb({ repo = repo, number = data.number })
  end)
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
  check(Api, "require('snacks.gh.api')")
  for _, fn in ipairs({ "view", "refresh" }) do
    check(Api and type(Api[fn]) == "function", "snacks.gh.api." .. fn)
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
