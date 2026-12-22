#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture="$(mktemp -d "${TMPDIR:-/tmp}/unifieddev-licence-test.XXXXXX")"
trap 'rm -rf "$fixture"' EXIT

names=(LICENCE.md LICENSE LICENSE.txt COPYING)
index=0
jq -r '.pins[] | [.identity, .location] | @tsv' Package.resolved | while IFS=$'\t' read -r identity location; do
  checkout="${${location:t}%.git}"
  mkdir -p "$fixture/checkouts/$checkout"
  cp LICENSE "$fixture/checkouts/$checkout/${names[$(( index % ${#names} + 1 ))]}"
  index=$(( index + 1 ))
done
zsh Tools/package-licences.sh "$fixture/UnifiedDev.app" "$fixture/checkouts"
notices="$fixture/UnifiedDev.app/Contents/Resources/Licences"
cmp LICENSE-THIRD-PARTY.md "$notices/ThirdParty.txt"
cmp Resources/Licences/Lucide.txt "$notices/Lucide.txt"
cmp Package.resolved "$notices/Package.resolved"
grep -q "^ISC License" "$notices/Lucide.txt"
grep -q "^## Lucide" "$notices/ThirdParty.txt"
cmp LICENSE "$notices/UnifiedDev.txt"
pins=0
for identity in $(jq -r '.pins[].identity' Package.resolved); do
  cmp LICENSE "$notices/Packages/$identity.txt"
  pins=$(( pins + 1 ))
done
(( pins > 0 )) || { echo "Package.resolved named no packages" >&2; exit 1; }
[[ "$(ls "$notices/Packages" | wc -l | tr -d ' ')" == "$pins" ]] || {
  echo "Packaging shipped notices for packages Package.resolved does not name" >&2
  exit 1
}
core=Sources/Core/Support/Acknowledgements.swift
grep -q 'packagesDirectoryName = "Packages"' "$core" || { echo "Core no longer reads Packages/" >&2; exit 1; }
grep -q 'resolvedFileName = "Package.resolved"' "$core" || { echo "Core no longer reads Package.resolved" >&2; exit 1; }
grep -q '"\\(identity).txt"' "$core" || { echo "Core no longer reads <identity>.txt" >&2; exit 1; }
if zsh Tools/package-licences.sh "$fixture/Incomplete.app" "$fixture/missing" >/dev/null 2>&1; then
  echo "Packaging accepted missing dependency notices" >&2
  exit 1
fi
rm -f "$fixture/checkouts/"*/(LICENCE.md|LICENSE|LICENSE.txt|COPYING)(N[1])
if zsh Tools/package-licences.sh "$fixture/OneMissing.app" "$fixture/checkouts" >/dev/null 2>&1; then
  echo "Packaging accepted a package with no notice" >&2
  exit 1
fi
echo "Licence packaging checks passed"
