#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:-${TMPDIR:-/tmp}/unifieddev-start-hold}"
if [ -d "$out" ] && [ -n "$(ls -A "$out")" ] && [ ! -f "$out/.start-hold-probe" ]; then
  echo "$out already holds files this probe did not write; give it an empty or new directory." >&2
  exit 1
fi
mkdir -p "$out"
touch "$out/.start-hold-probe"
bin_dir="$(swift build --show-bin-path)"
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-start-hold-probe.XXXXXX")"
probe_app="$probe_root/Unified Dev Start Hold Probe.app"
mkdir -p "$probe_app/Contents/MacOS"
cp "$bin_dir/UnifiedDev" "$probe_app/Contents/MacOS/UnifiedDev"
cp Resources/Info.plist "$probe_app/Contents/Info.plist"
ditto Resources "$probe_app/Contents/Resources"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier io.akira.unifieddev.dev.start-hold-probe' "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleName Unified Dev Start Hold Probe' "$probe_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' "$probe_app/Contents/Info.plist"
codesign --force --deep --sign - "$probe_app" >/dev/null 2>&1

if ! grep -q -- 'start-hold-probe' "$probe_app/Contents/MacOS/UnifiedDev"; then
  echo "Build the debug app with swift build before running this probe." >&2
  exit 1
fi

shell_home="$(cd "$probe_root" && pwd -P)/shell"
mkdir -p "$shell_home/bin"
cat > "$shell_home/bin/claude" <<'AGENT'
#!/bin/bash
case "${@: -1}" in
  cold) ;;
  closed) exec -a claude /bin/sleep 60 ;;
  *) exit 127 ;;
esac
(
  sleep 20
  for count in {1..800}; do
    echo "Loading $count"
    if [ -e "$ZDOTDIR/report-now" ] && [ ! -e "$UD_CLI_STATUS_FILE" ]; then
      mkdir -p "$(dirname "$UD_CLI_STATUS_FILE")"
      printf '{"hook_event_name":"SessionStart","source":"startup"}' > "$UD_CLI_STATUS_FILE"
    fi
    sleep 0.2
  done
) &
exec -a claude /bin/sleep 200
AGENT
chmod +x "$shell_home/bin/claude"
printf 'export PATH="%s/bin:$PATH"\n' "$shell_home" > "$shell_home/.zshrc"
cp "$shell_home/.zshrc" "$shell_home/.zprofile"

rm -f "$out"/*.png(N) "$out/report.json"
open -g -n -W -a "$probe_app" --env "UD_DB_PATH=$probe_root/probe.sqlite" \
  --env "UD_WORKSPACES_ROOT=$probe_root/workspaces" --env SHELL=/bin/zsh --env "ZDOTDIR=$shell_home" \
  --stdout "$probe_root/probe.stdout" --stderr "$probe_root/probe.log" \
  --args --start-hold-probe "$out/report.json" --window-hidden \
  -onboarding.completed YES -ApplePersistenceIgnoreState YES -preview.holdsSeededQuotas YES &
waiter=$!
for _ in {1..280}; do
  kill -0 "$waiter" 2>/dev/null || break
  sleep 1
done
if kill -0 "$waiter" 2>/dev/null; then
  pkill -f "$(basename "$probe_root")/.*/MacOS/UnifiedDev" || true
  cat "$probe_root/probe.log" >&2 || true
  echo "The start hold probe did not finish within 280 seconds; evidence: $probe_root" >&2
  exit 1
fi
cat "$probe_root/probe.log"
count="$(find "$out" -name '*.png' | wc -l | tr -d ' ')"
echo "Start hold probe wrote $count images and a report to $out"
if ! /usr/bin/python3 -I -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1])).get("passed") else 1)' "$out/report.json"; then
  echo "The start hold probe failed; report: $out/report.json, evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root"
