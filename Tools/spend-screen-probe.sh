#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/probe-app.sh

out="${1:-${TMPDIR:-/tmp}/unifieddev-spend-screen}"
out="${out:a}"
ud_claim_probe_output "$out" .spend-screen-probe
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-spend-screen-probe.XXXXXX")"
probe_app="$probe_root/Unified Dev Spend Screen Probe.app"
ud_assemble_probe_app "$probe_app" spend-screen-probe --spend-screen-probe

rm -f "$out"/*.png(N)
open -g -n -W -a "$probe_app" --env "UD_DB_PATH=$probe_root/probe.sqlite" \
  --stdout "$probe_root/probe.stdout" --stderr "$probe_root/probe.log" \
  --args --spend-screen-probe "$out" &
ud_wait_for_probe $! "$probe_app" "$probe_root/probe.log" 120
cat "$probe_root/probe.log"
if ! grep -q ', 0 complaints$' "$probe_root/probe.log"; then
  echo "The spend screen probe failed; images: $out, evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root" "$out"/world-*(N)
