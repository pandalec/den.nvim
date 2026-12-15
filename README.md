# den.nvim

Neovim client for den: opens tools (yazi, lazygit,
scooter, shell, ...) as tabs of the project window, and falls back to
floating zmx terminals when Neovim does not run inside a den session.

## Requirements

- Neovim nightly (uses `vim.async`)
- `den` >= 0.2.1 (`DEN_SESSION` / `DEN_PROJECT` are exported into tool
  processes, so the identity survives `:restart`)

## Usage

```lua
vim.pack.add({ { src = "<repo>", name = "den.nvim" } })
require("den")

require("den").open("btop", { "btop" })
require("den.tools").yazi_buffer_dir()
```

- `open(tool, argv, { dir })` - tool tab via `den tool`, else float
- `send(tool, argv, text, { dir })` - open the tool and paste `text`
- `edit(files, opts)` - open files in this Neovim (called by tools)
- `quit_all()` - quit Neovim and end its tool sessions
- `tools` - launchers: lazygit, yazi, scooter, jitui, shell, ...

## Clipboard

Inside a den session Neovim copies through the terminal (OSC 52): the session
can be drawn on another machine's screen, where a local `wl-copy` would fill
that machine's clipboard instead of the one in front of you. This is a default
only - a `vim.g.clipboard` of your own wins.
# den.nvim
