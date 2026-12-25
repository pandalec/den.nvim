# den.nvim

Neovim client for [den](https://github.com/pandalec/den): opens tools (yazi,
lazygit, scooter, shell, ...) as tabs of the workspace screen, and falls back
to floating terminals when Neovim does not run inside a den session.

Part of my personal workflow: den manages persistent sessions, den.nvim
opens tools from Neovim, and den-android reaches the same sessions from my
phone.

## Requirements

- Neovim nightly (uses `vim.async`)
- `den` >= 0.10.12 (`DEN_SESSION` / `DEN_WORKSPACE` are exported into tool
  processes, so the identity survives `:restart`)

## Usage

```lua
vim.pack.add({ { src = "<repo>", name = "den.nvim" } })
require("den")

require("den").open("btop", { "btop" })
require("den.tools").yazi_buffer_dir()
```

- `open(tool, argv, { dir })` - tool tab via `den tab`, else float; a nil or
  empty `argv` marks a configured tool: the host `[[tools]]` registry (or the
  tool name on PATH) supplies the command, and outside den it warns instead
  of floating
- `send(tool, argv, text, { dir })` - open the tool and paste `text`
- `edit(files, opts)` - open files in this Neovim (called by tools)
- `quit_all()` - quit Neovim and end its tool sessions
- `tools` - launchers: lazygit, yazi, scooter, jitui, shell, ...

## Clipboard

Inside a den session Neovim copies through the terminal (OSC 52): the session
can be drawn on another machine's screen, where a local `wl-copy` would fill
that machine's clipboard instead of the one in front of you. This is a default
only - a `vim.g.clipboard` of your own wins.
