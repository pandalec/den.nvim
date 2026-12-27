local async = vim.async
local syswait = async.wrap(3, function(cmd, opts, on_exit)
  return vim.system(cmd, opts, function(result)
    vim.schedule(function() on_exit(result) end)
  end)
end)

local M = {}

local TIMEOUT = 2000

local function notify(msg, level)
  vim.schedule(function() vim.notify(msg, level) end)
end

local function main_loop()
  async.await(function(done)
    local timer = vim.uv.new_timer()
    timer:start(
      0,
      0,
      vim.schedule_wrap(function()
        timer:close()
        done()
      end)
    )
    return timer
  end)
end

local function await(args, opts, timeout)
  local cmd = vim.list_extend({ "den" }, args)
  local guard = async.run(function()
    local task = async.run(function() return syswait(cmd, vim.tbl_extend("force", { text = true }, opts or {})) end)
    local result = async.timeout(timeout or TIMEOUT, task)
    main_loop()
    return result
  end)
  local ok, result = async.pawait(guard)
  if not ok then return end
  return result
end

local function run(args, opts)
  local result = await(args, opts)
  if result and result.code == 0 then return vim.trim(result.stdout or "") end
end

function M.available() return vim.fn.executable("den") == 1 end

function M.sessions()
  local out = run({ "list", "-j" })
  if not out or out == "" then return end
  local ok, list = pcall(vim.json.decode, out)
  if not ok or type(list) ~= "table" then return end
  local map = {}
  for _, info in ipairs(list) do
    if type(info) == "table" and info.name then
      map[info.name] = {
        name = info.name,
        attached = info.attached == true,
        created = info.created,
        cwd = info.cwd,
        workspace = info.workspace,
        labels = info.labels or {},
      }
    end
  end
  return map
end

function M.attached_map()
  local sessions = M.sessions()
  if not sessions then return end
  local map = {}
  for name, info in pairs(sessions) do map[name] = info.attached end
  return map
end

function M.surface(name)
  local out = run({ "env", name, "GHOSTTY_SURFACE_ID" })
  if not out or out == "" then return end
  local ok, decoded = pcall(vim.json.decode, out)
  if ok and type(decoded) == "table" and type(decoded.value) == "string" and decoded.value:match("^0x%x+$") then
    return decoded.value
  end
end

local function detach_on_error(args, result)
  if result.code == 0 then return end
  notify(("den %s failed: %s"):format(args[1], vim.trim(result.stderr or "")), vim.log.levels.ERROR)
end

M.tab_timeout = 10000

function M.tool(name, dir, argv, env)
  local args = { "tab", name, dir }
  for key, value in pairs(env or {}) do table.insert(args, ("--env=%s=%s"):format(key, value)) end
  if argv and #argv > 0 then
    table.insert(args, "--")
    vim.list_extend(args, argv)
  end
  local result = await(args, nil, M.tab_timeout)
  if not result then
    notify("den tab gave no answer; the tab may still open, retry to attach to it", vim.log.levels.WARN)
    return
  end
  if result.code ~= 0 then
    notify(("den tab failed: %s"):format(vim.trim(result.stderr or "")), vim.log.levels.ERROR)
    return
  end
  local out = vim.trim(result.stdout or "")
  local session = out:match("^opened ([^\n]+)$") or out:match("^([^\n]+) already open$")
  if not session then
    notify("den tab returned unexpected output: " .. out, vim.log.levels.WARN)
    return
  end
  return session
end

function M.focus(name)
  vim.system({ "den", "focus", name }, { text = true }, function(result) detach_on_error({ "focus" }, result) end)
end

function M.ready(name)
  local screen = run({ "capture", "--visible", name })
  return screen ~= nil and screen:find("\27[?2004h", 1, true) ~= nil
end

function M.send(name, data)
  return run({ "send", name }, { stdin = data }) ~= nil
end

function M.kill_detached(names)
  if not names or #names == 0 then return true end
  local args = vim.list_extend({ "den", "kill", "--force" }, names)
  vim.system(args, { text = true }, function() end)
  return true
end

function M.kill(names)
  if not names or #names == 0 then return true end
  local args = vim.list_extend({ "kill", "--force" }, names)
  return run(args) ~= nil
end

function M.present(surface)
  if not (surface and surface:match("^0x%x+$")) then return end
  local class = "com.mitchellh.ghostty"
  vim.system({
    "gdbus",
    "call",
    "--session",
    "--dest",
    class,
    "--object-path",
    "/" .. class:gsub("%.", "/"),
    "--method",
    "org.gtk.Actions.Activate",
    "present-surface",
    ("[<uint64 %s>]"):format(surface),
    "{}",
  }, { text = true }, function(result)
    if result.code == 0 then return end
    notify("Could not focus tab: " .. vim.trim(result.stderr or ""), vim.log.levels.ERROR)
  end)
end

return M
