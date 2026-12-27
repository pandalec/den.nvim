# Changelog

## 0.1.0

Initial release of den.nvim, fixing the den CLI contract breaks reported in
issues #2 and #3.

### Fixes

- `send()` and `shell_send()` now target the session name that `den tab`
  prints (`opened <session>` / `<session> already open`) instead of a
  locally predicted name. The old prediction used plain `sha256(dir)`, which
  never matched dend's machine-and-home-based hash, so text was sent to a
  nonexistent session. The prediction code is removed; floating terminals use
  a local key that is never sent to den.
- The readiness probe uses `den capture --visible`. The removed
  `den capture --screen` flag is gone, and exact-argv tests fail if it ever
  reappears.
- `den list -j` parsing reads the current `workspace` field instead of the
  stale `project` field. Representative real fixtures cover `workspace`,
  `host`, absent/false `remote`, `remote=true`, and `viewed_from` entries.

### Timeout behavior (issue #3 investigation)

The two-second `async.timeout` risk was reproduced against the real client
before any change and did not reproduce as a leak on Neovim 0.13.0 nightly:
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

- 64 tests in `tests/configured_tools.lua`, 45 contract tests in
  `tests/client_contract.lua` (fixtures, exact argv, JSON parsing), 10 timeout
  tests in `tests/timeout.lua`.
- `.github/workflows/ci.yml` runs the unit/contract suite and a real-daemon
  integration lane on every push and pull request, against den 0.10.12
  (minimum) and 0.11.0 (current) on GitHub-hosted runners.
- `tests/integration/run.sh` verifies in a headless, fully isolated daemon
  that `send()` and `shell_send()` deliver text to the correct tool tab and
  that `client.tool` returns the daemon's actual session name.

### Evidence

Evidence links are added here before tagging: the pull request, its CI runs,
and the integration lane output for both den versions.

## Requirements

- Neovim nightly (vim.async; tested with 0.13.0)
- den >= 0.10.12 (minimum, integration-tested) and 0.11.0 (current,
  integration-tested)
