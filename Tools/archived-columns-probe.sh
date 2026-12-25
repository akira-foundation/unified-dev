#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/probe-bundle.sh

out="${1:-${TMPDIR:-/tmp}/unifieddev-archived-columns}"
ud_probe_evidence "$out" .archived-columns-probe
probe_root="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-archived-columns-probe.XXXXXX")" && pwd -P)"
rm -f "$out"/*.json(N) "$out"/*.log(N)

look() {
  local name="$1" width="$2" size="$3"
  local root="$probe_root/$name"
  local app="$root/Unified Dev Archived Columns Probe $name.app"
  ud_probe_bundle "$app" "io.akira.unifieddev.dev.archived-columns-probe-$name" archived-columns
  open -g -n -W -a "$app" --env "UD_PREVIEW_ROOT=$root" --env "UD_DB_PATH=$root/probe.sqlite" \
    --env "UD_WORKSPACES_ROOT=$root/workspaces" --env "UD_TRANSCRIPT_HOME=$root/transcripts" \
    --stdout "$root/probe.stdout" --stderr "$out/$name.log" \
    --args --archived-columns-probe "$out/$name.json" \
    --window-available-width "$width" --window-size "$size" --window-parked \
    -onboarding.completed YES -ApplePersistenceIgnoreState YES -preview.holdsSeededQuotas YES &
  ud_probe_wait $! "$app" 150
}

mkdir -p "$probe_root/wide" "$probe_root/narrow"
look wide 4000 1600x900 &
wide=$!
look narrow 600 860x700 &
narrow=$!
failed=()
wait "$wide" || true
wait "$narrow" || true
for name in wide narrow; do
  echo "== $name"
  cat "$out/$name.log" 2>/dev/null || echo "the probe wrote nothing"
  ud_probe_passed "$out/$name.json" || failed+=("$name")
done
if (( ${#failed} )); then
  echo "The archived columns probe failed in ${(j:, :)failed}; reports: $out, evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root"
