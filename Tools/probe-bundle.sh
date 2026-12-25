#!/bin/zsh

ud_probe_bundle() {
  local app="$1" bundle_id="$2" flag="$3"
  local bin_dir
  bin_dir="$(swift build --show-bin-path)"
  if ! grep -q -- "$flag" "$bin_dir/UnifiedDev"; then
    echo "Build the debug app with swift build before running this probe." >&2
    return 1
  fi
  mkdir -p "$app/Contents/MacOS"
  cp "$bin_dir/UnifiedDev" "$app/Contents/MacOS/UnifiedDev"
  cp Resources/Info.plist "$app/Contents/Info.plist"
  ditto Resources "$app/Contents/Resources"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle_id" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName ${app:t:r}" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' "$app/Contents/Info.plist"
  codesign --force --deep --sign - "$app" >/dev/null 2>&1
}

ud_probe_evidence() {
  local out="$1" mark="$2"
  if [ -d "$out" ] && [ -n "$(ls -A "$out")" ] && [ ! -f "$out/$mark" ]; then
    echo "$out already holds files this probe did not write; give it an empty or new directory." >&2
    return 1
  fi
  mkdir -p "$out"
  touch "$out/$mark"
}

ud_probe_wait() {
  local waiter="$1" app="$2" seconds="$3"
  local waited=0
  while kill -0 "$waiter" 2>/dev/null; do
    if (( waited >= seconds )); then
      pkill -f "${app:a}/Contents/MacOS/UnifiedDev" || true
      echo "${app:t:r} did not finish within $seconds seconds." >&2
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
}

ud_probe_passed() {
  /usr/bin/python3 -I -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1])).get("passed") is True else 1)' "$1" 2>/dev/null
}
