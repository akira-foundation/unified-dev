#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/probe-app.sh

out="${1:-${TMPDIR:-/tmp}/unifieddev-archived-columns}"
out="${out:a}"
ud_claim_probe_output "$out" .archived-columns-probe
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-archived-columns-probe.XXXXXX")"
rm -f "$out"/*.json(N)

typeset -A waiters
for name available size in wide 4000 1600x900 narrow 600 860x700; do
  root="$probe_root/$name"
  app="$root/Unified Dev Archived Columns $name.app"
  mkdir -p "$root"
  ud_assemble_probe_app "$app" "archived-columns-probe-$name" --archived-columns-seeded
  open -g -n -W -a "$app" --env "UD_PREVIEW_ROOT=$root" --env "UD_DB_PATH=$root/probe.sqlite" \
    --env "UD_WORKSPACES_ROOT=$root/workspaces" --env "UD_TRANSCRIPT_HOME=$root/transcripts" \
    --stdout "$root/probe.stdout" --stderr "$root/probe.log" \
    --args --archived-columns-probe "$out/$name.json" --window-available-width "$available" \
    --window-size "$size" --window-hidden \
    -onboarding.completed YES -ApplePersistenceIgnoreState YES -preview.holdsSeededQuotas YES &
  waiters[$name]="$!"
done

failed=()
for name in wide narrow; do
  root="$probe_root/$name"
  ud_wait_for_probe "$waiters[$name]" "$root/Unified Dev Archived Columns $name.app" "$root/probe.log" 150 \
    || failed+=("$name")
  cat "$root/probe.log" || true
  /usr/bin/python3 -I -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1])).get("passed") else 1)' \
    "$out/$name.json" || failed+=("$name")
done
if (( $#failed )); then
  echo "The archived columns probe failed for ${(u)failed}; reports: $out, evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root"
