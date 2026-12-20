#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

bin_dir="$(swift build --show-bin-path)"
out="${1:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/unifieddev-about-probe}"
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-about-probe.XXXXXX")"
probe_app="$probe_root/Unified Dev About Probe.app"
mkdir -p "$probe_app/Contents/MacOS" "$probe_app/Contents/Resources" "$out"
cp "$bin_dir/UnifiedDev" "$probe_app/Contents/MacOS/UnifiedDev"
cp Resources/Info.plist "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier io.akira.unifieddev.about-probe' "$probe_app/Contents/Info.plist"

if ! grep -q -- '--about-probe' "$probe_app/Contents/MacOS/UnifiedDev"; then
  echo "Build the debug app with swift build before running this probe." >&2
  exit 1
fi

deployment="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
xcrun actool "$PWD/Resources/UnifiedDev.icon" "$PWD/Resources/Assets.xcassets" \
  --compile "$probe_app/Contents/Resources" --app-icon UnifiedDev \
  --output-partial-info-plist "$probe_root/icon.plist" --platform macosx --target-device mac \
  --minimum-deployment-target "$deployment" --errors --warnings >/dev/null || true
rm -f "$probe_app/Contents/Resources/UnifiedDev.icns"

scratch="$(dirname "$(dirname "$bin_dir")")"
while [[ ! -d "$scratch/checkouts" && "$scratch" != "/" ]]; do scratch="$(dirname "$scratch")"; done
zsh Tools/package-licences.sh "$probe_app" "$scratch/checkouts"
codesign --force --deep --sign - "$probe_app" >/dev/null 2>&1

result=0
open -g -n -W -a "$probe_app" --stdout "$out/probe.out" --stderr "$out/probe.log" \
  --args --about-probe "$out" || result=$?
cat "$out/probe.log"
grep -q ", 0 complaints" "$out/probe.log" || result=1
ls "$out"/about-*.png "$out"/acknowledgements-*.png || true
(( $(ls "$out"/about-*.png 2>/dev/null | wc -l) == 4 )) || result=1
(( $(ls "$out"/acknowledgements-*.png 2>/dev/null | wc -l) == 2 )) || result=1
rm -rf "$probe_root"
exit $result
