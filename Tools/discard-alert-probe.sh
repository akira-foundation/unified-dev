#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:-${TMPDIR:-/tmp}/unifieddev-discard-alert}"
if [ -d "$out" ] && [ -n "$(ls -A "$out")" ] && [ ! -f "$out/.discard-alert-probe" ]; then
  echo "$out already holds files this probe did not write; give it an empty or new directory." >&2
  exit 1
fi
mkdir -p "$out"
touch "$out/.discard-alert-probe"
bin_dir="$(swift build --show-bin-path)"
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-discard-alert-probe.XXXXXX")"
probe_app="$probe_root/Unified Dev Discard Alert Probe.app"
mkdir -p "$probe_app/Contents/MacOS"
cp "$bin_dir/UnifiedDev" "$probe_app/Contents/MacOS/UnifiedDev"
cp Resources/Info.plist "$probe_app/Contents/Info.plist"
ditto Resources "$probe_app/Contents/Resources"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier io.akira.unifieddev.discard-alert-probe' "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleName Unified Dev Discard Alert Probe' "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' "$probe_app/Contents/Info.plist"
codesign --force --deep --sign - "$probe_app" >/dev/null 2>&1

if ! grep -q -- '--discard-alert-probe' "$probe_app/Contents/MacOS/UnifiedDev"; then
  echo "Build the debug app with swift build before running this probe." >&2
  exit 1
fi

rm -f "$out"/*.png(N)
open -g -n -W -a "$probe_app" --env "UD_DB_PATH=$probe_root/probe.sqlite" \
  --stdout "$probe_root/probe.stdout" --stderr "$probe_root/probe.log" \
  --args --discard-alert-probe "$out" &
waiter=$!
for _ in {1..90}; do
  kill -0 "$waiter" 2>/dev/null || break
  sleep 1
done
if kill -0 "$waiter" 2>/dev/null; then
  pkill -f "$probe_app/Contents/MacOS/UnifiedDev" || true
  cat "$probe_root/probe.log" >&2 || true
  echo "The discard alert probe did not finish within 90 seconds; evidence: $probe_root" >&2
  exit 1
fi
cat "$probe_root/probe.log"
if ! grep -q ', 0 complaints$' "$probe_root/probe.log"; then
  echo "The discard alert probe failed; images: $out, evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root"
