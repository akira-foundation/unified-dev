#!/usr/bin/env bash
set -euo pipefail

[ $# -eq 3 ] || { echo "usage: changelog-section.sh <changelog> <section> <tag>" >&2; exit 2; }
changelog="$1"
section="$2"
expected="${3#v}"

[ -f "$changelog" ] || { echo "changelog-section: no changelog at $changelog" >&2; exit 1; }
[ -f "$section" ] || { echo "changelog-section: no section at $section" >&2; exit 1; }

if ! grep -q '[^[:space:]]' "$section"; then
  cat "$changelog"
  exit 0
fi

heading="$(grep -m1 '^## ' "$section" || true)"
version="$(sed -nE 's/^## \[([^]]+)\].*/\1/p' <<< "$heading")"
[ -n "$version" ] || { echo "changelog-section: the section does not open with a '## [<version>]' heading" >&2; exit 1; }
if [ "$version" != "$expected" ]; then
  echo "changelog-section: git-cliff wrote the section of $version, not of $expected, so $expected has no entries of its own and nothing is written" >&2
  cat "$changelog"
  exit 0
fi
[ "$(grep -c '^## ' "$section")" -eq 1 ] || { echo "changelog-section: the section for $version holds more than one version" >&2; exit 1; }

awk -v section="$section" -v version="$version" '
  BEGIN {
    while ((getline line < section) > 0) text = text line "\n"
    close(section)
    own = "## [" version "]"
  }
  /^## / {
    if (!inserted) { printf "%s", text; inserted = 1 }
    replacing = index($0, own) == 1
    if (replacing) next
  }
  !replacing { print }
  END { if (!inserted) printf "%s", text }
' "$changelog"
