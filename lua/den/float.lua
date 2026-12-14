local M = {}

local floats = {}

local function geometry()
  local ui = vim.api.nvim_list_uis()[1] or { width = vim.o.columns, height = vim.o.lines }
  local width, height = math.floor(ui.width * 0.98), math.floor(ui.height * 0.9)
  return {
    relative = "editor",
    width = width,
    height = height,
    col = math.floor((vim.o.columns - width) / 2),
    row = math.floor((vim.o.lines - height) / 2),
  }
end

local function show(entry)
  vim.api.nvim_open_win(
    entry.buf,
    true,
    vim.tbl_extend("force", geometry(), {
      border = "rounded",
      title = " " .. entry.title .. " ",
      title_pos = "center",
      style = "minimal",
    })
  )
  vim.cmd.startinsert()
end

local function live(name)
  local entry = floats[name]
  if entry and vim.api.nvim_buf_is_valid(entry.buf) then return entry end
end

function M.focus(name)
  local entry = live(name)
  if not entry then return false end
  local win = vim.fn.win_findbuf(entry.buf)[1]
  if win then
    vim.api.nvim_set_current_win(win)
    vim.cmd.startinsert()
  else
    show(entry)
  end
  return true
end

function M.attach(name, argv, opts)
  local entry = { buf = vim.api.nvim_create_buf(false, true), title = opts.title, args = opts.args }
  floats[name] = entry
  show(entry)
  local ok, job = pcall(vim.fn.jobstart, argv, {
    term = true,
    cwd = opts.cwd,
    env = opts.env,
    on_exit = function()
      if floats[name] == entry then floats[name] = nil end
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(entry.buf) then vim.api.nvim_buf_delete(entry.buf, { force = true }) end
      end)
    end,
  })
  if not ok then
    floats[name] = nil
    vim.api.nvim_buf_delete(entry.buf, { force = true })
    vim.notify(job, vim.log.levels.ERROR)
    return false
  end
  entry.job = job

  vim.keymap.set("t", "<C-q>", "<Cmd>hide<CR>", { buffer = entry.buf, silent = true, desc = "Hide TUI float" })
  vim.api.nvim_create_autocmd("WinClosed", {
    buffer = entry.buf,
    callback = function() vim.schedule(vim.cmd.checktime) end,
  })
  return true
end

function M.ready(name)
  local entry = live(name)
  if not entry then return false end
  local text = table.concat(vim.api.nvim_buf_get_lines(entry.buf, 0, -1, false), "\n")
  local settled = text:match("%S") ~= nil and text == entry.seen
  entry.seen = text
  return settled
end

function M.send(name, data)
  local entry = live(name)
  return entry ~= nil and vim.fn.chansend(entry.job, data) > 0
end

function M.stale(name, args)
  local entry = live(name)
  return entry ~= nil and entry.args ~= args
end

function M.close(name)
  local entry = live(name)
  if entry then vim.api.nvim_buf_delete(entry.buf, { force = true }) end
end

function M.hide_all()
  for _, entry in pairs(floats) do
    for _, win in ipairs(vim.fn.win_findbuf(entry.buf)) do
      vim.api.nvim_win_close(win, false)
    end
  end
end

function M.close_all()
  for name in pairs(floats) do
    M.close(name)
  end
end

vim.api.nvim_create_autocmd("VimResized", {
  group = vim.api.nvim_create_augroup("config-workspace-float-resize", { clear = true }),
  callback = function()
    local config = geometry()
    for _, entry in pairs(floats) do
      for _, win in ipairs(vim.fn.win_findbuf(entry.buf)) do
        vim.api.nvim_win_set_config(win, config)
      end
    end
  end,
})

return M
