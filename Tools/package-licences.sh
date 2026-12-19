#!/bin/zsh
# Copy notices from the exact dependency checkouts SwiftPM built, before signing the bundle.
# Missing notices fail packaging rather than silently shipping an incomplete distribution.
set -euo pipefail

bundle="${1:?app bundle required}"
checkouts="${2:?SwiftPM checkouts directory required}"
source_root="$(cd "$(dirname "$0")/.." && pwd)"
resolved="$source_root/Package.resolved"
notices="$bundle/Contents/Resources/Licences"
mkdir -p "$notices/Packages"

copy_notice() {
  [[ -s "$1" ]] || { echo "Missing licence notice: $1" >&2; return 1; }
  cp "$1" "$notices/$2"
}

copy_notice "$source_root/LICENSE" UnifiedDev.txt
copy_notice "$source_root/LICENSE-THIRD-PARTY.md" ThirdParty.txt
copy_notice "$source_root/Resources/Licences/Lucide.txt" Lucide.txt
copy_notice "$resolved" Package.resolved

jq -r '.pins[] | [.identity, .location] | @tsv' "$resolved" | while IFS=$'\t' read -r identity location; do
  checkout="${${location:t}%.git}"
  found=""
  for name in LICENSE LICENSE.txt LICENSE.md LICENCE LICENCE.txt LICENCE.md COPYING COPYING.txt; do
    if [[ -s "$checkouts/$checkout/$name" ]]; then
      found="$checkouts/$checkout/$name"
      break
    fi
  done
  copy_notice "${found:-$checkouts/$checkout/LICENSE}" "Packages/$identity.txt"
done
