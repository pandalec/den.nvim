# Changelog

## 0.1.0

Initial release of den.nvim, fixing the den CLI contract breaks reported in
issues #2 and #3.

### Fixes

- `send()` and `shell_send()` now target the session name that `den tab`
  prints (`opened <session>` / `<session> already open`) instead of a
  locally predicted name. The old prediction used plain `sha256(dir)`, which
  never matched dend's machine-and-home-based hash, so text was sent to a
  nonexistent session. Den tabs use the daemon-returned name; floating
  terminals keep the previous `M.session_name` value purely as a local float
  key that is never sent to den.
- The readiness probe uses `den capture --visible`. The removed
  `den capture --screen` flag is gone, and exact-argv tests fail if it ever
  reappears.
- `den tab` no longer fails silently: a timeout or unparseable reply now
  raises a clear notification (noting the tab may still open and can be
  retried), and the reply parser accepts exactly one output line, rejecting
  multiline output.
- `den list -j` parsing reads the current `workspace` field instead of the
  stale `project` field. Representative real fixtures cover `workspace`,
  `host`, absent/false `remote`, `remote=true`, and `viewed_from` entries.
- The self-open guard is a read-only preflight: when `DEN_WORKSPACE` is set,
  the would-be tab name is `DEN_WORKSPACE:slug(tool)`, so opening the tool
  that matches the current `DEN_SESSION` warns before any `den tab` call and
  creates no session. A post-launch comparison against the daemon-returned
  name remains as a backstop. The integration lane proves self-open creates
  no additional session.

### Timeout behavior (issue #3 investigation)

The two-second `async.timeout` risk was reproduced against the real client
before any change and did not reproduce as a leak on Neovim 0.13.0:
vim.async's cooperative cancellation closes the `vim.system` handle, which
terminates the direct child at the deadline, and late exit callbacks are
dropped. Measured and pinned by `tests/timeout.lua`:

- a child that outlives the deadline is terminated and the call returns nil
  (measured 2001 ms);
- a child that ignores SIGTERM delays the return while cancellation escalates
  (measured 4001 ms) and is still terminated;
- late results never reach the caller and produce no notifications;
- a grandchild process of the timed-out child is not killed (observed; den CLI
  calls in these paths spawn no persistent grandchildren).

No timeout code was changed and no leak fix is claimed.

### Tests and CI

- 114 tests in `tests/configured_tools.lua`, 50 contract tests in
  `tests/client_contract.lua` (fixtures, exact argv, JSON parsing), 10 timeout
  tests in `tests/timeout.lua`: 174 host-safe tests, all passing on
  Neovim 0.13.0. Coverage includes different-argv and configured-vs-explicit
  requests not joining, three concurrent waiters sharing one open,
  quit-vs-waiter double-pawait, failed-owner error propagation, and empty
  DEN_WORKSPACE handling.
- `.github/workflows/ci.yml` runs the unit/contract suite and a real-daemon
  integration lane on every push and pull request, against den 0.10.12
  (minimum) and 0.11.0 (current) on GitHub-hosted runners, with
  `permissions: contents: read`. Checkout is an inline, object-format-aware
  git step: this repository uses git object-format=sha256, which
  actions/checkout could not fetch (it initializes a sha1 local repository
  and then fails on the raw 64-hex commit SHA with "couldn't find remote
  ref"). Zero third-party actions remain, and every downloaded artifact
  (Neovim, den/dend, zmx) is verified against a SHA-256 digest pinned in the
  workflow before use.
- `tests/integration/run.sh` verifies in a headless, fully isolated daemon
  that `send()` and `shell_send()` deliver text to the correct tool tab and
  that `client.tool` returns the daemon's actual session name.
- Concurrent `send()` calls for the same complete launch request (tool,
  realpath dir, configured/explicit argv identity) share the in-flight open
  instead of dropping text as "still being opened". Identical requests
  produce one tab open and deliver every payload; different argv or
  configured-vs-explicit requests launch separately and keep their own
  executable check. Owner task errors propagate to waiters as a
  "failed to open" notification instead of failing silently. The order of
  two concurrent sends is not guaranteed.
- An empty `DEN_WORKSPACE` is treated as absent, matching the CLI; the dead
  "still being opened" branch is removed (only quitting returns false).

### Evidence

- Host-safe suite: 174/174 passing on Neovim 0.13.0 (114 + 50 + 10 above),
  run fresh at HEAD 9a6ea209af7b6a8cfccdabef701decdeac51c81140322b5e6671459ce3f38756
  and again in CI (links below).
- Real-daemon lane on the disposable VM den-a with den/dend 0.11.0: 10/10
  checks passed at HEAD 65220445647da77e2a53fc7878a4b56159aa3cbd460dac6d5c0b6fade96397dd.
- Real-daemon lane on den-a with the separate den/dend 0.10.12 toolchain
  (minimum version): 10/10 checks passed at the same HEAD, including the
  bracketed-paste readiness probe working through `den capture --visible`.
- Both VM lanes run headless (`compositor no`) with private HOME/XDG/ZMX
  state; the default guest daemon and system den were never touched. The
  VM-lane HEAD differs from the final code HEAD only in
  `.github/workflows/ci.yml` and these docs; `lua/` and `tests/` are
  byte-identical.
- CI on pull request #4 (https://github.com/pandalec/den.nvim/pull/4) at HEAD
  9a6ea209af7b6a8cfccdabef701decdeac51c81140322b5e6671459ce3f38756, all
  checks green: unit 174/174 and real-daemon integration 10/10 at both den
  0.10.12 and 0.11.0.
  - push run: https://github.com/pandalec/den.nvim/actions/runs/52180555330
  - pull_request run: https://github.com/pandalec/den.nvim/actions/runs/52180560362
- Earlier CI attempts at HEAD 6522044 failed inside actions/checkout before
  any test step (the sha256 object-format fetch issue fixed by the inline
  checkout step); those runs are preserved, not hidden:
  - https://github.com/pandalec/den.nvim/actions/runs/52179060382
  - https://github.com/pandalec/den.nvim/actions/runs/52179075432

### Residual caveats

- The order of two concurrent sends to the same tab is not guaranteed.
- Outside den, the float key is tool+dir based while in-flight open sharing
  is keyed by the complete request, so two concurrent opens of the same tool
  and directory with different argv can race on the shared float name (one
  request can close or attach over the other's float, and a send can land in
  the other request's float). Den tab opens are keyed by the complete request
  and are not affected. Judged low and contrived; not redesigned in 0.1.0.
- Lua and Rust slug rules can diverge for non-ASCII tool names; shipped tool
  names are ASCII, and the post-launch self-open backstop covers any mismatch.
- Errors inside fire-and-forget async tasks outside the handled paths follow
  vim.async top-level task semantics; every handled path (open failure,
  not-ready, send failure, quitting) notifies explicitly.

## Requirements

- Neovim 0.13+ (vim.async; tested with 0.13.0)
- den >= 0.10.12 (minimum; VM lane passed on den-a) and 0.11.0 (current;
  VM lane passed on den-a)
