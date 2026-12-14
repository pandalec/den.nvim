local workspace = require("den")

local M = {}

local function warn(msg) vim.notify(msg, vim.log.levels.WARN) end

local function buffer_file()
  local file = vim.api.nvim_buf_get_name(0)
  if file ~= "" then return vim.fn.fnamemodify(file, ":p") end
end

local function project_root()
  if vim.b.project_root then return vim.b.project_root end
  local file = buffer_file()
  return (file and vim.fs.root(file, ".git")) or vim.fs.root(vim.fn.getcwd(), ".git")
end

function M.lazygit()
  local root = vim.fs.root(vim.fn.getcwd(), ".git")
  if not root then return warn("This is not a Git repository!") end
  workspace.open("lazygit", { "lazygit" }, { dir = root })
end

function M.yazi(dir) workspace.open("yazi", { "yazi" }, { dir = dir }) end

function M.yazi_buffer_dir()
  local file = buffer_file()
  M.yazi(file and vim.fs.dirname(file) or vim.fn.getcwd())
end

local SCOOTER_ARGS = { "--hidden", "--fixed-strings", "--files-to-exclude=ansible/**,build/**,.git/**" }

local function scooter_target(scope)
  local file = buffer_file()
  if not file then
    if scope == "file" then return warn("No file in current buffer") end
    return vim.fn.getcwd()
  end
  if scope == "file" then return file end
  if scope == "dir" then return vim.fs.dirname(file) end
  return project_root() or vim.fn.getcwd()
end

function M.scooter(scope, search_text)
  local target = scooter_target(scope or "root")
  if not target then return end
  local argv = vim.list_extend({ "scooter" }, SCOOTER_ARGS)
  if search_text and search_text ~= "" then vim.list_extend(argv, { "--search-text", search_text }) end
  table.insert(argv, target)
  workspace.open("scooter", argv)
end

local function dev_binary(name)
  local path = vim.fn.expand(("~/Git/github.com/%s/target/release/%s"):format(name, name))
  if vim.fn.executable(path) ~= 1 then
    return warn(("Build %s first: cargo build --release in ~/Git/github.com/%s"):format(name, name))
  end
  return path
end

local function jitui_root()
  if not vim.env.JITUI_JIRA_TOKEN then
    return warn("JITUI_JIRA_TOKEN is missing; restart fish and Neovim so private.fish exports it")
  end
  local root = project_root()
  if not root then return warn("This is not a Git repository!") end
  return root
end

function M.jitui()
  local root = jitui_root()
  if not root then return end
  workspace.open("jitui", { "jitui" }, { dir = root })
end

function M.jitui_local()
  local root = jitui_root()
  if not root then return end
  local binary = dev_binary("jitui")
  if not binary then return end
  workspace.open("jitui-local", { binary }, { dir = root })
end

for _, tool in ipairs({ "gratui", "claude", "vibe" }) do
  M[tool] = function() workspace.open(tool, { tool }) end
end

function M.gratui_local()
  local binary = dev_binary("gratui")
  if not binary then return end
  workspace.open("gratui-local", { binary })
end

local function shell_dir(scope)
  local file = buffer_file()
  if scope == "buf" then return file and vim.fs.dirname(file) or vim.fn.getcwd() end
  return project_root() or vim.fn.getcwd()
end

function M.shell(scope) workspace.open("shell", { vim.o.shell }, { dir = shell_dir(scope) }) end

function M.shell_send(scope, text)
  if text and text:match("%S") then workspace.send("shell", { vim.o.shell }, text, { dir = shell_dir(scope) }) end
end

return M
