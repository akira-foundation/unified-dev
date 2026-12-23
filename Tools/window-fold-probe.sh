#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:-${TMPDIR:-/tmp}/unifieddev-window-fold}"
if [ -d "$out" ] && [ -n "$(ls -A "$out")" ] && [ ! -f "$out/.window-fold-probe" ]; then
  echo "$out already holds files this probe did not write; give it an empty or new directory." >&2
  exit 1
fi
mkdir -p "$out"
touch "$out/.window-fold-probe"
bin_dir="$(swift build --show-bin-path)"
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-window-fold-probe.XXXXXX")"
probe_app="$probe_root/Unified Dev Window Fold Probe.app"
mkdir -p "$probe_app/Contents/MacOS"
cp "$bin_dir/UnifiedDev" "$probe_app/Contents/MacOS/UnifiedDev"
cp Resources/Info.plist "$probe_app/Contents/Info.plist"
ditto Resources "$probe_app/Contents/Resources"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier io.akira.unifieddev.dev.window-fold-probe' "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleName Unified Dev Window Fold Probe' "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' "$probe_app/Contents/Info.plist"
codesign --force --deep --sign - "$probe_app" >/dev/null 2>&1

if ! grep -q -- 'window-fold-probe' "$probe_app/Contents/MacOS/UnifiedDev"; then
  echo "Build the debug app with swift build before running this probe." >&2
  exit 1
fi

rm -f "$out"/*.png(N) "$out/report.json"
open -g -n -W -a "$probe_app" --env "UD_DB_PATH=$probe_root/probe.sqlite" \
  --env "UD_WORKSPACES_ROOT=$probe_root/workspaces" \
  --stdout "$probe_root/probe.stdout" --stderr "$probe_root/probe.log" \
  --args --window-fold-probe "$out/report.json" --window-hidden \
  -onboarding.completed YES -ApplePersistenceIgnoreState YES -preview.holdsSeededQuotas YES &
waiter=$!
for _ in {1..150}; do
  kill -0 "$waiter" 2>/dev/null || break
  sleep 1
done
if kill -0 "$waiter" 2>/dev/null; then
  pkill -f "$(basename "$probe_root")/.*/MacOS/UnifiedDev" || true
  cat "$probe_root/probe.log" >&2 || true
  echo "The window fold probe did not finish within 150 seconds; evidence: $probe_root" >&2
  exit 1
fi
cat "$probe_root/probe.log"
count="$(find "$out" -name '*.png' | wc -l | tr -d ' ')"
echo "Window fold probe wrote $count images and a report to $out"
if ! /usr/bin/python3 -I -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1])).get("passed") else 1)' "$out/report.json"; then
  echo "The window fold probe failed; report: $out/report.json, evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root"
