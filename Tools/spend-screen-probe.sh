#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
source Tools/probe-bundle.sh

out="${1:-${TMPDIR:-/tmp}/unifieddev-spend-screen}"
out="${out:a}"
ud_probe_evidence "$out" .spend-screen-probe
probe_root="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-spend-screen-probe.XXXXXX")"
probe_app="$probe_root/Unified Dev Spend Screen Probe.app"
ud_probe_bundle "$probe_app" io.akira.unifieddev.dev.spend-screen-probe --spend-screen-probe

rm -f "$out"/*.png(N) "$out/report.json"
open -g -n -W -a "$probe_app" --env "UD_DB_PATH=$probe_root/probe.sqlite" \
  --stdout "$probe_root/probe.stdout" --stderr "$probe_root/probe.log" \
  --args --spend-screen-probe "$probe_root/shots" &
finished=0
ud_probe_wait $! "$probe_app" 120 || finished=1
cp "$probe_root"/shots/*.png(N) "$probe_root"/shots/report.json(N) "$out" 2>/dev/null || true
cat "$probe_root/probe.log" || true
if (( finished )) || ! ud_probe_passed "$out/report.json"; then
  echo "The spend screen probe failed; photographs and report: $out, evidence: $probe_root" >&2
  exit 1
fi
rm -rf "$probe_root"
