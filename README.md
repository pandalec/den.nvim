# den.nvim

Neovim client for [den](https://github.com/pandalec/den): opens tools (yazi,
lazygit, scooter, shell, ...) as tabs of the workspace screen, and falls back
to floating terminals when Neovim does not run inside a den session.

Part of my personal workflow: den manages persistent sessions, den.nvim
opens tools from Neovim, and den-android reaches the same sessions from my
phone.

## Requirements

- Neovim 0.13+ (uses `vim.async`; tested with 0.13.0)
- `den` >= 0.10.12 (`DEN_SESSION` / `DEN_WORKSPACE` are exported into tool
  processes, so the identity survives `:restart`). The plugin reads the session
  name that `den tab` prints, probes readiness with `den capture --visible`,
  and parses the `workspace` field of `den list -j`; all three are present in
  0.10.12 and later. 0.10.12 and 0.11.0 are exercised by the integration lane.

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

## Testing

Unit and contract tests mock `vim.system` and need no den daemon:

```sh
for t in tests/*.lua; do nvim --headless -l "$t"; done
```

`tests/integration/run.sh` is the real-daemon lane: it starts a headless dend
(`screen.backend = "none"`) with private `HOME`, `XDG_CONFIG_HOME`,
`XDG_STATE_HOME`, `XDG_RUNTIME_DIR`, `XDG_CACHE_HOME` and `ZMX_DIR`, proves no
daemon is reachable through that private environment before creating anything,
opens a workspace, and verifies that `send()` and `shell_send()` deliver text
to the correct tool tab.
Run it only inside a disposable VM or a CI runner, never on a machine with
active den sessions. It requires `EXPECT_DEN_VERSION` and checks the installed
`den --version` against it; `EXPECT_HOSTNAME` and `ASSIGNMENT_MARKER` add
identity checks when set. CI runs the unit suite and this lane on every push
and pull request against den 0.10.12 and 0.11.0.

At the tested HEAD both den-a VM lanes passed 10/10 (den 0.10.12 and den
0.11.0) and the host-safe suite passed 174/174 on Neovim 0.13.0. CI is green
on pull request #4 (https://github.com/pandalec/den.nvim/pull/4): 174/174
unit and 10/10 real-daemon integration at both den 0.10.12 and 0.11.0 (runs
https://github.com/pandalec/den.nvim/actions/runs/52180555330 and
https://github.com/pandalec/den.nvim/actions/runs/52180560362). Full evidence
links are in CHANGELOG.md.
