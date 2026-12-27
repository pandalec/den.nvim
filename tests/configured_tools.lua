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
local float_attach = {}

vim.system = function(cmd, opts, on_exit)
  table.insert(system_calls, { cmd = cmd, opts = opts })
  local stdout = ""
  if cmd[1] == "den" and cmd[2] == "tab" then
    stdout = "opened 0badf00d-ws:" .. cmd[3] .. "\n"
  elseif cmd[1] == "den" and cmd[2] == "capture" then
    stdout = "\27[?2004h\27[?2004l"
  elseif cmd[1] == "den" and cmd[2] == "list" then
    stdout = "[]"
  end
  if on_exit then on_exit({ code = 0, stdout = stdout, stderr = "" }) end
  return { pid = 1 }
end

vim.notify = function(msg, level) table.insert(notifications, { msg = msg, level = level }) end

local executable_map = { den = 1, sh = 1, scooter = 1, lazygit = 1, yazi = 1, gratui = 1, vibe = 1 }
vim.fn.executable = function(name) return executable_map[name] or 0 end

package.loaded["den.float"] = {
  stale = function() return false end,
  focus = function() return false end,
  attach = function(name, argv, opts)
    table.insert(float_attach, { name = name, argv = argv, opts = opts })
    return true
  end,
  close = function() end,
  ready = function() return true end,
  send = function() return true end,
  hide_all = function() end,
  close_all = function() end,
}

vim.env.DEN_SESSION = nil
vim.env.XDG_RUNTIME_DIR = nil

local den = require("den")
local client = require("den.client")
local tools = require("den.tools")

local async = vim.async

local function run_async(fn)
  local done, result = false, nil
  async.run(function()
    result = fn()
    done = true
  end)
  vim.wait(3000, function() return done end, 10)
  return result
end

local function pump(ms) vim.wait(ms or 100, function() return false end, 10) end

local function wait_for(cond)
  local ok = vim.wait(3000, cond, 10)
  pump(100)
  return ok
end

local function dashdash(cmd)
  for i, v in ipairs(cmd) do
    if v == "--" then return i end
  end
end

local function slice(t, from)
  local out = {}
  for j = from, #t do table.insert(out, t[j]) end
  return out
end

local function last_cmd() return system_calls[#system_calls].cmd end

local tool_name = run_async(function() return client.tool("lazygit", "/tmp", nil, { NVIM = "sock" }) end)
eq("client tool returns den reported name", tool_name, "0badf00d-ws:lazygit")
local c = last_cmd()
eq("client nil argv prefix", { c[1], c[2], c[3], c[4] }, { "den", "tab", "lazygit", "/tmp" })
eq("client nil argv env", c[5], "--env=NVIM=sock")
eq("client nil argv length", #c, 5)
check("client nil argv omits --", dashdash(c) == nil, vim.inspect(c))

run_async(function() client.tool("yazi", "/tmp", {}, nil) end)
c = last_cmd()
eq("client empty argv length", #c, 4)
check("client empty argv omits --", dashdash(c) == nil, vim.inspect(c))

run_async(function() client.tool("scooter", "/tmp", { "scooter", "--hidden" }, { NVIM = "sock" }) end)
c = last_cmd()
local i = dashdash(c)
check("client explicit argv keeps --", i ~= nil, vim.inspect(c))
eq("client explicit argv env before --", c[5], "--env=NVIM=sock")
eq("client explicit argv after --", slice(c, i + 1), { "scooter", "--hidden" })

vim.env.DEN_WORKSPACE = "testws"

local before = #system_calls
den.open("lazygit", nil, { dir = "/tmp" })
check("open configured reaches den", wait_for(function() return #system_calls > before end))
c = last_cmd()
eq("open configured prefix", { c[1], c[2], c[3], c[4] }, { "den", "tab", "lazygit", "/tmp" })
check("open configured omits --", dashdash(c) == nil, vim.inspect(c))

before = #system_calls
den.open("scooter", { "scooter", "--hidden", "/tmp" }, { dir = "/tmp" })
check("open explicit reaches den", wait_for(function() return #system_calls > before end))
c = last_cmd()
i = dashdash(c)
check("open explicit keeps --", i ~= nil, vim.inspect(c))
eq("open explicit argv after --", slice(c, i + 1), { "scooter", "--hidden", "/tmp" })

local nbefore = #notifications
before = #system_calls
den.open("ghost", { "no-such-binary-xyz" }, { dir = "/tmp" })
check("open explicit inside den checks executable", wait_for(function() return #notifications > nbefore end))
check("open explicit inside den missing binary no den call", #system_calls == before, vim.inspect(system_calls))
check("open explicit missing binary text", notifications[#notifications].msg:find("not found", 1, true) ~= nil)

before = #system_calls
tools.yazi("/tmp")
check("tools.yazi reaches den", wait_for(function() return #system_calls > before end))
c = last_cmd()
eq("tools.yazi prefix", { c[1], c[2], c[3], c[4] }, { "den", "tab", "yazi", "/tmp" })
check("tools.yazi omits --", dashdash(c) == nil, vim.inspect(c))

before = #system_calls
tools.lazygit()
check("tools.lazygit reaches den", wait_for(function() return #system_calls > before end))
c = last_cmd()
local root = vim.uv.fs_realpath(vim.fn.getcwd())
eq("tools.lazygit prefix", { c[1], c[2], c[3], c[4] }, { "den", "tab", "lazygit", root })
check("tools.lazygit omits --", dashdash(c) == nil, vim.inspect(c))

for _, tool in ipairs({ "gratui", "claude", "vibe" }) do
  before = #system_calls
  tools[tool]()
  check("tools." .. tool .. " reaches den", wait_for(function() return #system_calls > before end))
  c = last_cmd()
  eq("tools." .. tool .. " tab name", c[3], tool)
  check("tools." .. tool .. " omits --", dashdash(c) == nil, vim.inspect(c))
end

before = #system_calls
tools.scooter("root")
check("tools.scooter reaches den", wait_for(function() return #system_calls > before end))
c = last_cmd()
i = dashdash(c)
check("tools.scooter keeps --", i ~= nil, vim.inspect(c))
local scooter_argv = slice(c, i + 1)
eq("tools.scooter argv head", { scooter_argv[1], scooter_argv[2], scooter_argv[3] }, { "scooter", "--hidden", "--fixed-strings" })

vim.env.DEN_WORKSPACE = nil

nbefore = #notifications
before = #system_calls
local abefore = #float_attach
den.open("lazygit", nil, { dir = "/tmp" })
check("configured outside den warns", wait_for(function() return #notifications > nbefore end))
check("configured outside den warning text", notifications[#notifications].msg:find("configured den tool", 1, true) ~= nil, notifications[#notifications].msg)
check("configured outside den no den call", #system_calls == before, vim.inspect(system_calls))
check("configured outside den no float", #float_attach == abefore)

before = #system_calls
den.open("btop", { "sh" }, { dir = "/tmp" })
check("explicit outside den floats", wait_for(function() return #float_attach > abefore end))
check("explicit outside den no den call", #system_calls == before, vim.inspect(system_calls))
eq("explicit outside den float argv", float_attach[#float_attach].argv, { "sh" })

nbefore = #notifications
local fbefore = #float_attach
den.open("btop", { "no-such-binary-xyz" }, { dir = "/tmp" })
check("explicit outside den missing binary warns", wait_for(function() return #notifications > nbefore end))
check("explicit outside den missing binary no float", #float_attach == fbefore)
check("explicit outside den not found text", notifications[#notifications].msg:find("not found", 1, true) ~= nil)

local previous_cwd = vim.fn.getcwd(-1, -1)
local temp = vim.fn.tempname()
local workspace_dir = temp .. "/workspace"
local buffer_dir = temp .. "/buffer"
vim.fn.mkdir(workspace_dir .. "/.git", "p")
vim.fn.mkdir(buffer_dir .. "/.git", "p")
vim.cmd("cd " .. vim.fn.fnameescape(workspace_dir))
vim.cmd("bcd " .. vim.fn.fnameescape(buffer_dir))
workspace_dir = vim.uv.fs_realpath(workspace_dir)
buffer_dir = vim.uv.fs_realpath(buffer_dir)
eq("cwd fixture global", vim.fn.getcwd(-1, -1), workspace_dir)
eq("cwd fixture buffer", vim.fn.getcwd(), buffer_dir)

vim.env.DEN_WORKSPACE = "testws"

before = #system_calls
den.open("vibe", nil)
check("den default reaches den with buffer cwd", wait_for(function() return #system_calls > before end))
c = last_cmd()
eq("den default ignores buffer cwd", c[4], workspace_dir)

before = #system_calls
tools.lazygit()
check("lazygit reaches den with buffer cwd", wait_for(function() return #system_calls > before end))
c = last_cmd()
eq("lazygit ignores buffer cwd", c[4], workspace_dir)

before = #system_calls
den.open("yazi", nil, { dir = buffer_dir })
check("explicit dir reaches den with buffer cwd", wait_for(function() return #system_calls > before end))
c = last_cmd()
eq("explicit dir beats workspace cwd", c[4], buffer_dir)

vim.env.DEN_WORKSPACE = nil

fbefore = #float_attach
den.open("btop", { "sh" })
check("outside den default floats with buffer cwd", wait_for(function() return #float_attach > fbefore end))
eq("outside den keeps buffer cwd", float_attach[#float_attach].opts.cwd, buffer_dir)

vim.env.DEN_WORKSPACE = "testws"
vim.o.shell = "sh"

local function find_send(from)
  for i = from + 1, #system_calls do
    local call = system_calls[i]
    if call.cmd[1] == "den" and call.cmd[2] == "send" then return call end
  end
end

before = #system_calls
den.send("alpha", { "sh" }, "echo hello", { dir = "/tmp" })
local send_call
check("den.send reaches den", wait_for(function()
  send_call = find_send(before)
  return send_call ~= nil
end))
eq("den.send targets the name den tab returned", send_call.cmd[3], "0badf00d-ws:alpha")
eq("den.send argv", { send_call.cmd[1], send_call.cmd[2] }, { "den", "send" })
check("den.send passes the payload on stdin", send_call.opts.stdin ~= nil and send_call.opts.stdin:find("echo hello", 1, true) ~= nil)

before = #system_calls
tools.shell_send("", "echo via shell send")
check("shell_send reaches den", wait_for(function()
  send_call = find_send(before)
  return send_call ~= nil
end))
eq("shell_send targets the name den tab returned", send_call.cmd[3], "0badf00d-ws:shell")
check("shell_send passes the payload on stdin", send_call.opts.stdin ~= nil and send_call.opts.stdin:find("echo via shell send", 1, true) ~= nil)

vim.env.DEN_WORKSPACE = nil

vim.cmd("bcd!")
vim.cmd("cd " .. vim.fn.fnameescape(previous_cwd))
vim.fn.delete(temp, "rf")

print(("passed %d, failed %d"):format(successes, #failures))
if #failures > 0 then
  vim.cmd("cq")
else
  vim.cmd("qa!")
end
