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

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")

local function write_fake(body)
  local f = assert(io.open(tmp .. "/den", "w"))
  f:write("#!/bin/sh\n" .. body .. "\n")
  f:close()
  vim.uv.fs_chmod(tmp .. "/den", 493)
end

-- PATH contains only the fake den, so these tests can never reach a real daemon.
vim.env.PATH = tmp

local notifications = {}
vim.notify = function(msg, level) table.insert(notifications, tostring(msg)) end

local async = vim.async
local client = require("den.client")

local function run_async(fn, wait_ms)
  local done, result = false, nil
  async.run(function()
    local ok, res = pcall(fn)
    result = { ok = ok, res = res }
    done = true
  end)
  vim.wait(wait_ms or 20000, function() return done end, 25)
  return done, result
end

local function readpid(name)
  local f = io.open(tmp .. "/" .. name, "r")
  if not f then return nil end
  local pid = tonumber(f:read("*l"))
  f:close()
  return pid
end

local function alive(pid)
  return pid ~= nil and vim.uv.fs_stat("/proc/" .. pid) ~= nil
end

local function wait_dead(pid, ms)
  return pid ~= nil and vim.wait(ms, function() return not alive(pid) end, 25)
end

local function cleanup(pids)
  for _, pid in ipairs(pids) do
    if alive(pid) then vim.uv.kill(pid, 9) end
  end
end

write_fake("echo $$ > " .. tmp .. "/p1.sh\n/bin/sleep 5 &\necho $! > " .. tmp .. "/p1.sleep\nwait\necho '[]'")
local t0 = vim.uv.now()
local done, result = run_async(function() return client.sessions() end)
local elapsed = vim.uv.now() - t0
local sh1, sl1 = readpid("p1.sh"), readpid("p1.sleep")
check("slow call returns", done)
check("slow call yields nil, not the late output", result ~= nil and result.ok and result.res == nil, vim.inspect(result))
check("timeout fired near 2s", elapsed >= 1500 and elapsed < 15000, "elapsed=" .. elapsed)
check("fake den was invoked", sh1 ~= nil)
check("timed-out child is terminated", wait_dead(sh1, 3000))
print(("INFO slow call elapsed=%dms child=%s grandchild=%s"):format(elapsed, tostring(sh1), tostring(sl1)))

wait_dead(sl1, 6000)
check("no late callback notifications", #notifications == 0, vim.inspect(notifications))
cleanup({ sh1, sl1 })

write_fake("echo '[]'")
local done2, result2 = run_async(function() return client.sessions() end)
check("client recovers after a timeout", done2 and result2 ~= nil and result2.ok and type(result2.res) == "table", vim.inspect(result2))

write_fake("echo $$ > " .. tmp .. "/p4.sh\ntrap '' TERM\n/bin/sleep 5 &\necho $! > " .. tmp .. "/p4.sleep\nwait\necho '[]'")
local t4 = vim.uv.now()
local done4, result4 = run_async(function() return client.sessions() end, 25000)
local elapsed4 = vim.uv.now() - t4
local sh4, sl4 = readpid("p4.sh"), readpid("p4.sleep")
check("sigterm-ignoring call returns", done4)
check("sigterm-ignoring call yields nil", result4 ~= nil and result4.ok and result4.res == nil, vim.inspect(result4))
check("sigterm-ignoring child is eventually terminated", wait_dead(sh4, 10000))
print(("INFO sigterm-ignoring call elapsed=%dms child=%s grandchild=%s"):format(elapsed4, tostring(sh4), tostring(sl4)))
cleanup({ sh4, sl4 })

vim.fn.delete(tmp, "rf")

print(("passed %d, failed %d"):format(successes, #failures))
if #failures > 0 then
  vim.cmd("cq")
else
  vim.cmd("qa!")
end
