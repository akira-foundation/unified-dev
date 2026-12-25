#!/bin/zsh

ud_claim_probe_output() {
  local out="$1" marker="$2"
  if [ -d "$out" ] && [ -n "$(ls -A "$out")" ] && [ ! -f "$out/$marker" ]; then
    echo "$out already holds files this probe did not write; give it an empty or new directory." >&2
    return 1
  fi
  mkdir -p "$out"
  touch "$out/$marker"
}

ud_assemble_probe_app() {
  local app="$1" slug="$2" flag="$3"
  local bin_dir
  bin_dir="$(swift build --show-bin-path)" || return 1
  if ! grep -q -- "$flag" "$bin_dir/UnifiedDev"; then
    echo "Build the debug app with swift build before running this probe." >&2
    return 1
  fi
  mkdir -p "$app/Contents/MacOS"
  cp "$bin_dir/UnifiedDev" "$app/Contents/MacOS/UnifiedDev"
  cp Resources/Info.plist "$app/Contents/Info.plist"
  ditto Resources "$app/Contents/Resources"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier io.akira.unifieddev.dev.$slug" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName Unified Dev $slug" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' "$app/Contents/Info.plist"
  codesign --force --deep --sign - "$app" >/dev/null 2>&1
}

ud_wait_for_probe() {
  local waiter="$1" app="$2" log="$3" limit="$4"
  for _ in {1..$limit}; do
    kill -0 "$waiter" 2>/dev/null || return 0
    sleep 1
  done
  pkill -f "${app:a}/Contents/MacOS/UnifiedDev" || true
  cat "$log" >&2 || true
  echo "The probe did not finish within $limit seconds; log: $log" >&2
  return 1
}
