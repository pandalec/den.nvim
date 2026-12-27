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

- 94 tests in `tests/configured_tools.lua`, 50 contract tests in
  `tests/client_contract.lua` (fixtures, exact argv, JSON parsing), 10 timeout
  tests in `tests/timeout.lua`: 154 host-safe tests, all passing on
  Neovim 0.13.0.
- `.github/workflows/ci.yml` runs the unit/contract suite and a real-daemon
  integration lane on every push and pull request, against den 0.10.12
  (minimum) and 0.11.0 (current) on GitHub-hosted runners, with
  `permissions: contents: read`. actions/checkout is pinned to a full commit
  SHA, and every downloaded artifact (Neovim, den/dend, zmx) is verified
  against a SHA-256 digest pinned in the workflow before use.
- `tests/integration/run.sh` verifies in a headless, fully isolated daemon
  that `send()` and `shell_send()` deliver text to the correct tool tab and
  that `client.tool` returns the daemon's actual session name.
- Concurrent `send()` calls for the same tool and directory now share the
  in-flight open instead of dropping text as "still being opened". Both
  payloads are delivered through one tab open; the order of two concurrent
  sends is not guaranteed.

### Evidence

Verified so far, at the commit this release is tagged from:

- Host-safe suite: 154/154 passing on Neovim 0.13.0 (94 + 50 + 10 above).
- Real-daemon lane on the disposable VM den-a with den/dend 0.11.0:
  10/10 checks passed, including both send paths landing in the correct tab
  and the self-open guard creating no session. Headless (`compositor no`),
  private HOME/XDG/ZMX state, default guest daemon untouched.
- Pending: the den 0.10.12 minimum-version lane (requires a main-agent
  controlled VM version switch), the CI runs (no pull request exists yet),
  and the evidence URLs, which are added here before tagging.

## Requirements

- Neovim 0.13+ (vim.async; tested with 0.13.0)
- den >= 0.10.12 (minimum; source-verified, VM lane pending) and 0.11.0
  (current; VM lane passed on den-a)
