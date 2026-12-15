#!/bin/bash
# Shared-simulator helper for agents working in parallel.
#
# This Mac has room for one booted simulator, so every agent shares it. Each agent builds
# with its own bundle id (so installs do not clobber each other) and takes a short lock
# while it has the screen.
#
#   Tools/dev/sim.sh build <name>
#       Builds the app in the current checkout with bundle id nz.malin.sally.<name> into
#       its own DerivedData. Prints the .app path on the last line.
#
#   Tools/dev/sim.sh shot <name> <out.png> [launch args...]
#       Takes the lock, installs and launches that build with the given launch arguments,
#       waits for the UI to settle, screenshots twice (the first can lag), keeps the second,
#       terminates the app and releases the lock.
#
#   Tools/dev/sim.sh lock <name>      take the lock for an interactive sequence (taps)
#   Tools/dev/sim.sh unlock <name>    release it. Hold it for under two minutes.
#
# Environment: SALLY_SIM overrides the simulator UDID, SALLY_SETTLE the settle seconds,
# SALLY_TEXT_SIZE a content size category for the shot (reset afterwards).

set -euo pipefail

UDID="${SALLY_SIM:-C8AD7042-5274-4884-B406-810E5CF7E0F9}"
# Shared by every agent on this Mac; a restart may clear it, so it is made when missing.
SCRATCH="${SALLY_SCRATCH:-/private/tmp/sally-sim}"
mkdir -p "$SCRATCH"
LOCK="$SCRATCH/sim.lock"
STALE_SECONDS=240

die() { echo "sim.sh: $*" >&2; exit 1; }

take_lock() {
  local owner="$1" waited=0
  while ! mkdir "$LOCK" 2>/dev/null; do
    local age=$(( $(date +%s) - $(stat -f %m "$LOCK" 2>/dev/null || date +%s) ))
    if [ "$age" -gt "$STALE_SECONDS" ]; then
      echo "sim.sh: breaking stale lock held by $(cat "$LOCK/owner" 2>/dev/null || echo unknown)" >&2
      rm -rf "$LOCK"
      continue
    fi
    sleep 2
    waited=$((waited + 2))
    [ "$waited" -gt 600 ] && die "gave up waiting for the simulator lock"
  done
  echo "$owner" > "$LOCK/owner"
}

release_lock() {
  local owner="$1"
  if [ -d "$LOCK" ] && [ "$(cat "$LOCK/owner" 2>/dev/null)" = "$owner" ]; then
    rm -rf "$LOCK"
  fi
}

app_path() { echo "$SCRATCH/dd-$1/Build/Products/Debug-iphonesimulator/Sally.app"; }

cmd="${1:-}"; name="${2:-}"
[ -n "$cmd" ] && [ -n "$name" ] || die "usage: sim.sh build|shot|lock|unlock <name> ..."
[[ "$name" =~ ^[a-z0-9]+$ ]] || die "name must be lowercase letters and digits"
bundle="nz.malin.sally.$name"

case "$cmd" in
  build)
    [ -f project.yml ] || die "run from the repo root of your checkout"
    xcodegen >/dev/null
    log="$SCRATCH/build-$name.log"
    if ! xcodebuild -project Sally.xcodeproj -scheme Sally -configuration Debug \
        -destination "platform=iOS Simulator,id=$UDID" \
        -derivedDataPath "$SCRATCH/dd-$name" \
        CODE_SIGN_IDENTITY="-" PRODUCT_BUNDLE_IDENTIFIER="$bundle" build >"$log" 2>&1; then
      grep -E "error:|warning:" "$log" | sort -u | head -60
      die "build failed, full log at $log"
    fi
    grep -E "warning:" "$log" | sort -u | head -40 || true
    echo "$(app_path "$name")"
    ;;
  shot)
    out="${3:-}"; [ -n "$out" ] || die "usage: sim.sh shot <name> <out.png> [launch args...]"
    shift 3
    app="$(app_path "$name")"
    [ -d "$app" ] || die "no build for $name, run: sim.sh build $name"
    take_lock "$name"
    trap 'release_lock "$name"' EXIT
    xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
    xcrun simctl install "$UDID" "$app"
    xcrun simctl privacy "$UDID" grant location "$bundle" >/dev/null 2>&1 || true
    if [ -n "${SALLY_TEXT_SIZE:-}" ]; then xcrun simctl ui "$UDID" content_size "$SALLY_TEXT_SIZE"; fi
    xcrun simctl terminate "$UDID" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl launch "$UDID" "$bundle" "$@" >/dev/null
    sleep "${SALLY_SETTLE:-4}"
    xcrun simctl io "$UDID" screenshot "$out" >/dev/null 2>&1
    sleep 1
    xcrun simctl io "$UDID" screenshot "$out" >/dev/null 2>&1
    xcrun simctl terminate "$UDID" "$bundle" >/dev/null 2>&1 || true
    if [ -n "${SALLY_TEXT_SIZE:-}" ]; then xcrun simctl ui "$UDID" content_size medium; fi
    echo "$out"
    ;;
  lock)
    take_lock "$name"
    echo "locked by $name, release with: Tools/dev/sim.sh unlock $name"
    ;;
  unlock)
    release_lock "$name"
    ;;
  *)
    die "unknown command $cmd"
    ;;
esac
