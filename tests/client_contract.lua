package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path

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

local function eq(name, got, want)
  check(name, vim.deep_equal(got, want), "got " .. vim.inspect(got) .. " want " .. vim.inspect(want))
end

local system_calls = {}
local notifications = {}
local mock = { code = 0, stdout = "", stderr = "", hang = false }

vim.system = function(cmd, opts, on_exit)
  table.insert(system_calls, { cmd = cmd, opts = opts })
  if mock.hang then return { pid = 1 } end
  if on_exit then on_exit({ code = mock.code, stdout = mock.stdout, stderr = mock.stderr }) end
  return { pid = 1 }
end

vim.notify = function(msg, level) table.insert(notifications, { msg = msg, level = level }) end
vim.fn.executable = function(name) return name == "den" and 1 or 0 end

local async = vim.async
local client = require("den.client")

local function run_async(fn)
  local done, result = false, nil
  async.run(function()
    result = fn()
    done = true
  end)
  vim.wait(3000, function() return done end, 10)
  return result
end

local function last_call() return system_calls[#system_calls] end
local function last_cmd() return last_call().cmd end

mock.stdout = "[]"
run_async(function() return client.sessions() end)
eq("sessions argv", last_cmd(), { "den", "list", "-j" })

local fixture = table.concat(vim.fn.readfile("tests/fixtures/list.json"), "\n")
mock.stdout = fixture
local sessions = run_async(function() return client.sessions() end)
check("fixture parses to a map", type(sessions) == "table", vim.inspect(sessions))

local tab = sessions["2f54d0d2-den.nvim:neovim"]
check("real tab entry present", tab ~= nil)
eq("tab workspace field", tab and tab.workspace, "2f54d0d2-den.nvim")
eq("tab attached", tab and tab.attached, false)
eq("tab created", tab and tab.created, 1798392788)
eq("tab cwd", tab and tab.cwd, "file://pndpc/home/panda/Git/github.com/den.nvim")
eq("tab labels kind", tab and tab.labels.kind, "tab")
eq("tab labels workspace", tab and tab.labels.workspace, "2f54d0d2-den.nvim")

local local_ws = sessions["88788a34-project"]
check("local workspace entry present", local_ws ~= nil)
eq("workspace entry attached", local_ws and local_ws.attached, false)
eq("workspace entry has no workspace field", local_ws and local_ws.workspace, nil)

local remote = sessions["6cfabae2-ntfy"]
check("remote workspace entry present", remote ~= nil)
eq("remote entry attached", remote and remote.attached, false)
eq("remote entry workspace", remote and remote.workspace, nil)
eq("remote entry cwd", remote and remote.cwd, "file://pandale.de/data/ntfy")

local viewed = sessions["54ad306d-.dotfiles:neovim"]
check("viewed_from entry present", viewed ~= nil)
eq("viewed_from entry attached", viewed and viewed.attached, true)
eq("viewed_from entry created", viewed and viewed.created, 2)
eq("viewed_from entry workspace absent", viewed and viewed.workspace, nil)
eq("viewed_from entry labels default", viewed and viewed.labels, {})

-- The last two fixture entries are synthetic parser cases: real den omits
-- remote=false and current dens emit workspace, never project.
local false_remote = sessions["0badf00d-sandbox:top"]
check("remote=false entry present", false_remote ~= nil)
eq("remote=false entry attached", false_remote and false_remote.attached, false)
eq("remote=false entry workspace", false_remote and false_remote.workspace, "0badf00d-sandbox")

local legacy = sessions["1badb002-legacy:neovim"]
check("legacy project entry present", legacy ~= nil)
eq("legacy project field is not read as workspace", legacy and legacy.workspace, nil)

mock.stdout = "\27[?2004h prompt"
local ready = run_async(function() return client.ready("0badf00d-sandbox:top") end)
eq("ready true when bracketed paste is visible", ready, true)
eq("ready argv uses --visible", last_cmd(), { "den", "capture", "--visible", "0badf00d-sandbox:top" })

mock.stdout = "plain prompt"
ready = run_async(function() return client.ready("0badf00d-sandbox:top") end)
eq("ready false without bracketed paste", ready, false)

mock.stdout = '{"sent":true}'
local sent = run_async(function() return client.send("0badf00d-sandbox:top", "payload") end)
eq("send result", sent, true)
eq("send argv", last_cmd(), { "den", "send", "0badf00d-sandbox:top" })
eq("send stdin", last_call().opts.stdin, "payload")

mock.stdout = '{"value":"0x1a2b"}'
local surface = run_async(function() return client.surface("0badf00d-sandbox:top") end)
eq("surface value", surface, "0x1a2b")
eq("surface argv", last_cmd(), { "den", "env", "0badf00d-sandbox:top", "GHOSTTY_SURFACE_ID" })

mock.stdout = ""
run_async(function() return client.kill({ "a", "b" }) end)
eq("kill argv", last_cmd(), { "den", "kill", "--force", "a", "b" })

mock.stdout = "opened 0badf00d-sandbox:top\n"
local name = run_async(function() return client.tool("top", "/tmp", { "/bin/sh" }, { NVIM = "sock" }) end)
eq("tool returns the session name den printed", name, "0badf00d-sandbox:top")
eq("tool argv", last_cmd(), { "den", "tab", "top", "/tmp", "--env=NVIM=sock", "--", "/bin/sh" })

mock.stdout = "0badf00d-sandbox:top already open\n"
name = run_async(function() return client.tool("top", "/tmp", nil, nil) end)
eq("tool parses the already open reply", name, "0badf00d-sandbox:top")
eq("tool nil argv argv", last_cmd(), { "den", "tab", "top", "/tmp" })

mock.code = 1
mock.stderr = "boom"
mock.stdout = ""
local nbefore = #notifications
name = run_async(function() return client.tool("top", "/tmp", nil, nil) end)
eq("tool failure returns nil", name, nil)
check("tool failure notifies", #notifications > nbefore and notifications[#notifications].msg:find("den tab failed", 1, true) ~= nil)
mock.code = 0
mock.stderr = ""

mock.stdout = "unexpected reply\n"
nbefore = #notifications
name = run_async(function() return client.tool("top", "/tmp", nil, nil) end)
eq("tool unparseable reply returns nil", name, nil)
check("tool unparseable reply notifies", #notifications > nbefore and notifications[#notifications].msg:find("unexpected output", 1, true) ~= nil)

mock.stdout = "opened 0badf00d-sandbox:top\nopened other\n"
nbefore = #notifications
name = run_async(function() return client.tool("top", "/tmp", nil, nil) end)
eq("tool rejects multiline output", name, nil)
check("tool multiline output notifies", #notifications > nbefore and notifications[#notifications].msg:find("unexpected output", 1, true) ~= nil)

mock.stdout = ""
mock.hang = true
client.tab_timeout = 200
nbefore = #notifications
local t0 = vim.uv.now()
name = run_async(function() return client.tool("top", "/tmp", nil, nil) end)
local elapsed = vim.uv.now() - t0
eq("tool timeout returns nil", name, nil)
check("tool timeout notifies", #notifications > nbefore and notifications[#notifications].msg:find("gave no answer", 1, true) ~= nil)
check("tool timeout respected the deadline", elapsed >= 150 and elapsed < 3000, "elapsed=" .. elapsed)
client.tab_timeout = 10000
mock.hang = false

client.focus("0badf00d-sandbox:top")
eq("focus argv", last_cmd(), { "den", "focus", "0badf00d-sandbox:top" })

local screened = {}
for _, call in ipairs(system_calls) do
  for _, arg in ipairs(call.cmd) do
    if arg == "--screen" then table.insert(screened, call.cmd) end
  end
end
eq("no recorded argv contains the removed --screen flag", screened, {})

print(("passed %d, failed %d"):format(successes, #failures))
if #failures > 0 then
  vim.cmd("cq")
else
  vim.cmd("qa!")
end
