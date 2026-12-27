local repo = vim.env.DEN_TEST_REPO
local dir = vim.env.DEN_TEST_DIR
local workspace = vim.env.DEN_TEST_WORKSPACE
assert(repo and dir and workspace, "DEN_TEST_REPO, DEN_TEST_DIR and DEN_TEST_WORKSPACE are required")

package.path = repo .. "/lua/?.lua;" .. repo .. "/lua/?/init.lua;" .. package.path
vim.cmd("cd " .. vim.fn.fnameescape(dir))
vim.o.shell = "bash"

local successes = 0
local failures = {}

local function check(name, cond, detail)
  if cond then
    successes = successes + 1
    print("PASS " .. name)
  else
    table.insert(failures, name)
    print("FAIL " .. name .. (detail and (": " .. detail) or ""))
  end
end

local notifications = {}
vim.notify = function(msg, level) table.insert(notifications, tostring(msg)) end

local den = require("den")
local client = require("den.client")
local tools = require("den.tools")
local async = vim.async

local function sleep(ms)
  async.await(function(done)
    local timer = vim.uv.new_timer()
    timer:start(ms, 0, vim.schedule_wrap(function()
      timer:close()
      done()
    end))
    return timer
  end)
end

local MARKER_A = "DEN_NVIM_SEND_ALPHA_7f3a1c"
local MARKER_B = "DEN_NVIM_SHELL_BETA_9c2e4b"

local function await_system(cmd)
  return async.await(function(done)
    vim.system(cmd, { text = true }, function(res)
      vim.schedule(function() done(res) end)
    end)
  end)
end

local function capture(name)
  local res = await_system({ "den", "capture", "--visible", name })
  return res.code == 0 and res.stdout or ""
end

local function session_names(kind)
  local res = await_system({ "den", "list", "-j" })
  if res.code ~= 0 then return {} end
  local ok, list = pcall(vim.json.decode, res.stdout)
  if not ok or type(list) ~= "table" then return {} end
  local names = {}
  for _, entry in ipairs(list) do
    if not kind or entry.kind == kind then names[entry.name] = true end
  end
  return names
end

local done = false
async.run(function()
  local ok, err = pcall(function()
    local alpha = workspace .. ":alpha"
    local shell = workspace .. ":shell"

    den.open("alpha", { "/bin/bash", "-i" }, { dir = dir })
    tools.shell("")

    local deadline = vim.uv.now() + 20000
    local names = {}
    while vim.uv.now() < deadline do
      names = session_names("tab")
      if names[alpha] and names[shell] then break end
      sleep(200)
    end
    check("alpha tab exists in den list", names[alpha] == true, vim.inspect(names))
    check("shell tab exists in den list", names[shell] == true, vim.inspect(names))

    local gamma = client.tool("gamma", dir, { "/bin/bash", "-i" }, nil)
    check("client.tool returns the daemon's session name", gamma == workspace .. ":gamma", tostring(gamma))

    den.send("alpha", { "/bin/bash", "-i" }, "echo " .. MARKER_A .. "\n", { dir = dir })
    tools.shell_send("", "echo " .. MARKER_B .. "\n")

    deadline = vim.uv.now() + 25000
    local got_a, got_b = false, false
    while vim.uv.now() < deadline and not (got_a and got_b) do
      if not got_a and capture(alpha):find(MARKER_A, 1, true) then got_a = true end
      if not got_b and capture(shell):find(MARKER_B, 1, true) then got_b = true end
      if not (got_a and got_b) then sleep(200) end
    end
    check("den.send delivered text to the alpha tab", got_a)
    check("shell_send delivered text to the shell tab", got_b)
    check("alpha marker absent from the shell tab", not capture(shell):find(MARKER_A, 1, true))
    check("shell marker absent from the alpha tab", not capture(alpha):find(MARKER_B, 1, true))

    vim.env.DEN_SESSION = workspace .. ":selftest"
    local nmark = #notifications
    local before_all = session_names()
    den.open("selftest", { "/bin/bash", "-i" }, { dir = dir })
    sleep(1000)
    local after_all = session_names()
    check("self-open creates no additional session", vim.deep_equal(before_all, after_all), vim.inspect(after_all))
    check("self-open warns", #notifications > nmark and notifications[#notifications]:find("is the session this Neovim runs in", 1, true) ~= nil, vim.inspect(notifications))
    vim.env.DEN_SESSION = nil
  end)
  if not ok then
    table.insert(failures, "integration error")
    print("FAIL integration error: " .. tostring(err))
  end
  done = true
end)

vim.wait(90000, function() return done end, 100)
check("integration run completed", done)

print(("passed %d, failed %d"):format(successes, #failures))
if #failures > 0 then
  vim.cmd("cq")
else
  vim.cmd("qa!")
end
