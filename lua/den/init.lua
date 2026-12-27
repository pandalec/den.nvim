local async = vim.async
local den = require("den.client")
local float = require("den.float")

local M = {}

local function notify(msg, level)
  vim.schedule(function() vim.notify(msg, level) end)
end

local function sleep(ms)
  async.await(function(done)
    local timer = vim.uv.new_timer()
    timer:start(
      ms,
      0,
      vim.schedule_wrap(function()
        timer:close()
        done()
      end)
    )
    return timer
  end)
end

local RUNTIME = vim.env.XDG_RUNTIME_DIR and vim.fs.joinpath(vim.env.XDG_RUNTIME_DIR, "nvim")

vim.env.ZMX_SESSION = nil

-- A den session can be drawn on another machine's screen, where a local
-- wl-copy fills the wrong clipboard. An explicit setting wins.
if vim.env.DEN_SESSION and vim.g.clipboard == nil then vim.g.clipboard = "osc52" end

local busy = {}
local quitting = false

local function slug(text) return (text:gsub("[^%w._-]", "_")) end

local function own() return vim.env.DEN_SESSION end

local function workspace_env()
  local ws = vim.env.DEN_WORKSPACE
  if ws and ws ~= "" then return ws end
end

local function request_key(tool, dir, argv, configured)
  local parts = { tool, dir, configured and "configured" or "explicit" }
  if not configured then vim.list_extend(parts, argv) end
  return table.concat(parts, "\0")
end

local function title(tool) return tool end

function M.surface()
  local session = own()
  if session then return den.available() and den.surface(session) or nil end
  return vim.env.GHOSTTY_SURFACE_ID
end

local server_id

local function listening(path)
  for _, server in ipairs(vim.fn.serverlist({ info = true })) do
    if server.addr == path then return true end
  end
end

local function server()
  if server_id or not RUNTIME then return server_id end
  local id = vim.v.servername:match("^" .. vim.pesc(RUNTIME) .. "/([%w._-]+)%.sock$")
  if not id then
    local ui = vim.api.nvim_list_uis()[1]
    local pid = ui and vim.tbl_get(vim.api.nvim_get_chan_info(ui.chan), "client", "attributes", "pid")
    if not pid then return end
    id = "ui-" .. pid
    local path = ("%s/%s.sock"):format(RUNTIME, id)
    vim.fn.mkdir(RUNTIME, "p")
    if not listening(path) and not pcall(vim.fn.serverstart, path) then return end
  end
  server_id = id
  return id
end

local function address()
  local id = server()
  return id and ("%s/%s.sock"):format(RUNTIME, id) or vim.v.servername
end

vim.api.nvim_create_autocmd("UIEnter", {
  group = vim.api.nvim_create_augroup("config-workspace-server", { clear = true }),
  callback = function()
    server()
    async.run(function()
      local name = own()
      if name then
        local display = (name:match("^%x+-(.+)$") or name):gsub(":.*$", "")
        vim.o.title = true
        vim.o.titlestring = string.char(0xEE, 0x9A, 0xAE) .. "  " .. display
        vim.api.nvim_ui_send("\27[?2031h\27]11;?\7")
        vim.api.nvim_create_autocmd("FocusGained", {
          group = vim.api.nvim_create_augroup("config-workspace-theme", { clear = true }),
          callback = function() vim.api.nvim_ui_send("\27]11;?\7") end,
        })
      end
    end)
  end,
})

function M.session_name(tool, dir)
  return ("%s-%s:%s"):format(
    vim.fn.sha256(dir):sub(1, 8),
    slug(vim.fs.basename(dir)),
    slug(tool)
  )
end

function M.default_dir()
  if workspace_env() then return vim.fn.getcwd(-1, -1) end
  return vim.fn.getcwd()
end

local function open(tool, argv, opts)
  local dir = opts.dir or M.default_dir()
  dir = vim.uv.fs_realpath(dir) or dir
  local name = M.session_name(tool, dir)
  local configured = argv == nil or #argv == 0
  local key = request_key(tool, dir, argv, configured)
  if quitting then return false end
  local inflight = busy[key]
  if inflight then
    local ok, target, target_name = async.pawait(inflight)
    if not ok then return nil, nil, target end
    return target, target_name
  end
  local function launch()
    if not configured and vim.fn.executable(argv[1]) == 0 then
      notify(argv[1] .. " not found", vim.log.levels.WARN)
      return nil
    end
    local ws = workspace_env()
    if ws and den.available() then
      if own() == ws .. ":" .. slug(tool) then
        notify(tool .. " is the session this Neovim runs in", vim.log.levels.WARN)
        return nil
      end
      local session = den.tool(tool, dir, argv, { NVIM = address() })
      if not session then return nil end
      if session == own() then
        notify(tool .. " is the session this Neovim runs in", vim.log.levels.WARN)
        return nil
      end
      return den, session
    end
    if configured then
      notify(tool .. " is a configured den tool and needs a den workspace", vim.log.levels.WARN)
      return nil
    end
    local args = vim.fn.sha256(table.concat(argv, "\0")):sub(1, 8)
    if float.stale(name, args) then float.close(name) end
    if float.focus(name) then return float, name end
    if float.attach(name, argv, { cwd = dir, title = title(tool), args = args }) then return float, name end
  end
  local task = async.run(function() return launch() end)
  busy[key] = task
  local ok, target, target_name = async.pawait(task)
  busy[key] = nil
  if not ok then return nil, nil, target end
  return target, target_name
end

function M.open(tool, argv, opts)
  async.run(function()
    local _, _, err = open(tool, argv, opts or {})
    if err then notify(("%s failed to open: %s"):format(tool, tostring(err)), vim.log.levels.WARN) end
  end)
end

function M.send(tool, argv, text, opts)
  async.run(function()
    local target, name, err = open(tool, argv, opts or {})
    if err then
      return notify(("Text not sent: %s failed to open: %s"):format(tool, tostring(err)), vim.log.levels.WARN)
    end
    if target == false then return notify("Text not sent: Neovim is quitting", vim.log.levels.WARN) end
    if not target then return end
    local body = text:gsub("\27%[20[01]~", ""):gsub("\n+$", "")
    local payload = "\5\21\27[200~" .. body .. "\27[201~\r"
    local deadline = vim.uv.now() + 10000
    while not target.ready(name) do
      if vim.uv.now() >= deadline then
        return notify("Text not sent: " .. tool .. " did not become ready", vim.log.levels.WARN)
      end
      sleep(100)
    end
    if not target.send(name, payload) then notify("Text not sent to " .. tool, vim.log.levels.WARN) end
  end)
end

function M.present()
  local session = own()
  if session and den.available() then
    den.focus(session)
    return
  end
  async.run(function()
    local surface = M.surface()
    if surface then den.present(surface) end
  end)
end

local EDIT_CMDS = { edit = "edit", split = "split", vsplit = "vsplit", tab = "tabedit" }

function M.edit(files, opts)
  if type(files) ~= "table" or #files == 0 then return end
  opts = opts or {}
  local cmd = EDIT_CMDS[opts.cmd or "edit"]
  if not cmd then error("edit: unknown cmd " .. tostring(opts.cmd)) end

  float.hide_all()
  if cmd ~= "edit" or vim.fn.expand("%:p") ~= vim.fn.fnamemodify(files[1], ":p") then
    vim.cmd(cmd .. " " .. vim.fn.fnameescape(files[1]))
  end
  if opts.line then vim.api.nvim_win_set_cursor(0, { math.min(opts.line, vim.api.nvim_buf_line_count(0)), 0 }) end
  for i = 2, #files do
    vim.cmd("tabedit " .. vim.fn.fnameescape(files[i]))
  end
  M.present()
end

local function quit()
  for _, task in ipairs(vim.tbl_values(busy)) do
    async.pawait(task)
  end
  local self = own()
  local tools = {}
  if self then
    local project = self:match("^(.+):[^:]+$") or self
    for name in pairs(den.sessions() or {}) do
      if name ~= self and name:match("^" .. vim.pesc(project) .. ":") then table.insert(tools, name) end
    end
  end
  local group = vim.api.nvim_create_augroup("config-workspace-quit", { clear = true })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    once = true,
    callback = function()
      float.close_all()
      if #tools == 0 then return end
      if den.available() then
        den.kill_detached(tools)
        return
      end
      if #vim.api.nvim_list_uis() == 0 then return end
      vim.fn.confirm(
        "den did not end these tool sessions, they keep running:\n" .. table.concat(tools, "\n"),
        "&Quit",
        1,
        "Error"
      )
    end,
  })
  local ok, err = pcall(vim.cmd.qall)
  if not ok then
    vim.api.nvim_del_augroup_by_id(group)
    vim.notify((tostring(err):gsub("^Vim[^:]*:", "")), vim.log.levels.ERROR)
  end
end

function M.quit_all()
  if quitting then return end
  quitting = true
  async.run(quit):on_complete(function() quitting = false end)
end

return M
