#!/bin/sh
set -eu

fail() { echo "FAIL $*" >&2; exit 1; }

[ -n "${EXPECT_DEN_VERSION:-}" ] || fail "EXPECT_DEN_VERSION is required"

host_name() {
  hostname 2>/dev/null || uname -n 2>/dev/null || cat /proc/sys/kernel/hostname 2>/dev/null
}

if [ -n "${EXPECT_HOSTNAME:-}" ]; then
  [ "$(host_name)" = "$EXPECT_HOSTNAME" ] || fail "hostname $(host_name) does not match $EXPECT_HOSTNAME"
fi

if [ -n "${ASSIGNMENT_MARKER:-}" ]; then
  [ -f "$ASSIGNMENT_MARKER" ] || fail "assignment marker $ASSIGNMENT_MARKER is missing"
  if [ -n "${EXPECT_MARKER_CONTENT:-}" ]; then
    grep -q "$EXPECT_MARKER_CONTENT" "$ASSIGNMENT_MARKER" || fail "assignment marker content mismatch"
  fi
fi

for bin in den dend zmx nvim bash python3; do
  command -v "$bin" >/dev/null 2>&1 || fail "missing required binary: $bin"
done

REPO=$(cd "$(dirname "$0")/../.." && pwd) || fail "cannot resolve the repository root"

den_version=$(den --version | awk '{print $2}')
[ "$den_version" = "$EXPECT_DEN_VERSION" ] || fail "den version $den_version does not match $EXPECT_DEN_VERSION"

ROOT=$(mktemp -d /tmp/den-nvim-integration.XXXXXX)
chmod 700 "$ROOT"
mkdir -p "$ROOT/home" "$ROOT/runtime" "$ROOT/config/den" "$ROOT/state" "$ROOT/cache" "$ROOT/zmx" "$ROOT/work"
chmod 700 "$ROOT/runtime" "$ROOT/zmx"
printf '[screen]\nbackend = "none"\n' > "$ROOT/config/den/den.toml"

HOME="$ROOT/home"
XDG_RUNTIME_DIR="$ROOT/runtime"
XDG_CONFIG_HOME="$ROOT/config"
XDG_STATE_HOME="$ROOT/state"
XDG_CACHE_HOME="$ROOT/cache"
ZMX_DIR="$ROOT/zmx"
export HOME XDG_RUNTIME_DIR XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME ZMX_DIR
unset DEN_SESSION DEN_WORKSPACE ZMX_SESSION NIRI_SOCKET WAYLAND_DISPLAY DISPLAY GHOSTTY_SURFACE_ID DEN_ROUTE DEN_CLIENT DBUS_SESSION_BUS_ADDRESS SSH_AUTH_SOCK

for var in HOME XDG_RUNTIME_DIR XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME ZMX_DIR; do
  eval "value=\$$var"
  case "$value" in
    "$ROOT"/*) ;;
    *) fail "$var is not inside the private root: $value" ;;
  esac
done

if den ping > /dev/null 2>&1; then
  fail "a den daemon is already reachable through the private environment"
fi
if [ -e "$XDG_RUNTIME_DIR/den.sock" ]; then
  fail "private runtime dir already contains a den.sock"
fi
if [ -n "$(zmx list 2>/dev/null)" ]; then
  fail "zmx already lists sessions in the private ZMX_DIR"
fi

DAEMON_PID=""
cleanup() {
  if [ -n "$DAEMON_PID" ]; then
    kill "$DAEMON_PID" 2>/dev/null || true
  fi
  zmx list 2>/dev/null | while read -r line; do
    name=$(echo "$line" | sed -n 's/.*name=\([^ 	]*\).*/\1/p')
    if [ -n "$name" ]; then
      zmx kill "$name" 2>/dev/null || true
    fi
  done
}
trap cleanup EXIT

cd "$ROOT/work"
git init -q . 2>/dev/null || true

dend > "$ROOT/daemon.log" 2>&1 &
DAEMON_PID=$!

i=0
until den ping > "$ROOT/ping.txt" 2>&1; do
  i=$((i + 1))
  [ "$i" -lt 40 ] || fail "daemon did not start; see $ROOT/daemon.log"
  sleep 0.25
done

grep -q "compositor no" "$ROOT/ping.txt" || fail "daemon is not headless: $(cat "$ROOT/ping.txt")"
grep -q "$ROOT/runtime/den.sock" "$ROOT/daemon.log" || fail "daemon is not serving the private socket"

den open "$ROOT/work" -- /bin/bash > /dev/null

WORKSPACE=$(den list -j | python3 -c 'import json,sys; print([e["name"] for e in json.load(sys.stdin) if e["kind"] == "workspace"][0])') || fail "could not read den list -j"
[ -n "$WORKSPACE" ] || fail "no workspace found after den open"

DEN_TEST_REPO="$REPO"
DEN_TEST_DIR="$ROOT/work"
DEN_TEST_WORKSPACE="$WORKSPACE"
DEN_WORKSPACE="$WORKSPACE"
export DEN_TEST_REPO DEN_TEST_DIR DEN_TEST_WORKSPACE DEN_WORKSPACE

echo "INFO den version: $den_version"
echo "INFO workspace: $WORKSPACE"
echo "INFO ping: $(cat "$ROOT/ping.txt")"

cd "$REPO"
nvim --headless -l tests/integration/integration.lua
