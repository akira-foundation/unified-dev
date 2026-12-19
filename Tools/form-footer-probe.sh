#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:-${TMPDIR:-/tmp}/unifieddev-form-footer}"
mkdir -p "$out"
bin_dir="$(swift build --show-bin-path)"
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-form-footer-probe.XXXXXX")"
probe_app="$probe_root/Unified Dev Form Footer Probe.app"
mkdir -p "$probe_app/Contents/MacOS"
cp "$bin_dir/UnifiedDev" "$probe_app/Contents/MacOS/UnifiedDev"
cp Resources/Info.plist "$probe_app/Contents/Info.plist"
ditto Resources "$probe_app/Contents/Resources"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier io.akira.unifieddev.form-footer-probe' "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleName Unified Dev Form Footer Probe' "$probe_app/Contents/Info.plist"
codesign --force --deep --sign - "$probe_app" >/dev/null 2>&1

if ! grep -q -- '--form-footer-probe' "$probe_app/Contents/MacOS/UnifiedDev"; then
  echo "Build the debug app with swift build before running this probe." >&2
  exit 1
fi

rm -f "$out"/*.png(N)
open -g -n -W -a "$probe_app" --env "UD_DB_PATH=$probe_root/probe.sqlite" \
  --stdout "$probe_root/probe.stdout" --stderr "$probe_root/probe.log" \
  --args --form-footer-probe "$out" &
waiter=$!
for _ in {1..150}; do
  kill -0 "$waiter" 2>/dev/null || break
  sleep 1
done
if kill -0 "$waiter" 2>/dev/null; then
  pkill -f "$probe_app/Contents/MacOS/UnifiedDev" || true
  cat "$probe_root/probe.log" >&2 || true
  echo "The form footer probe did not finish within 150 seconds; evidence: $probe_root" >&2
  exit 1
fi
cat "$probe_root/probe.log"
wanted="$(awk '$1 == "wrote" && $3 == "of" && $2 == $4 { print $2 }' "$probe_root/probe.log")"
count="$(find "$out" -name '*.png' | wc -l | tr -d ' ')"
echo "Form footer probe wrote $count images to $out"
if [ -z "$wanted" ] || [ "$wanted" -eq 0 ] || [ "$count" -ne "$wanted" ]; then
  echo "The probe reported ${wanted:-no} images and $count are on disk; evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root"
