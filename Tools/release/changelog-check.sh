#!/bin/zsh
set -euo pipefail

splice="${0:A:h}/changelog-section.sh"
repository="${1:-.}"
config="${2:-$repository/cliff.toml}"
config="${config:A}"
cd "$repository"

command -v git-cliff >/dev/null || { echo "changelog-check: git-cliff is not installed" >&2; exit 1; }

previous="$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>/dev/null || true)"
[ -n "$previous" ] || { echo "changelog-check: no release tag behind HEAD to compare against" >&2; exit 1; }

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cliff_errors="$scratch/cliff-errors"
notes="$(git-cliff --offline --config "$config" --use-branch-tags --unreleased --strip all 2>"$cliff_errors")" || {
  echo "changelog-check: git-cliff could not write the notes (--offline needs git-cliff 2.12.0 or newer):" >&2
  cat "$cliff_errors" >&2
  exit 1
}
next="$(git-cliff --offline --config "$config" --use-branch-tags --bumped-version 2>"$cliff_errors")" \
  && next="${next%%-*}" \
  && git-cliff --offline --config "$config" --use-branch-tags --unreleased --tag "$next" --strip header \
    >"$scratch/section.md" 2>"$cliff_errors" || {
  echo "changelog-check: git-cliff could not write the section of the next version:" >&2
  cat "$cliff_errors" >&2
  exit 1
}

changelog_on() {
  git show "$1:CHANGELOG.md" | awk -v own="## [$2]" '/^## / { inside = index($0, own) == 1 } !inside'
}

published_refs=(HEAD)
if git remote get-url origin >/dev/null 2>&1; then
  git fetch -q origin main || { echo "changelog-check: could not fetch origin/main, so what it published is unknown" >&2; exit 1; }
  published_refs+=(origin/main)
fi

published=""
for ref in "${published_refs[@]}"; do
  git cat-file -e "$ref:CHANGELOG.md" 2>/dev/null || continue
  being_written=""
  [ "$ref" = HEAD ] && being_written="${next#v}"
  published+="$(changelog_on "$ref" "$being_written")"$'\n'
done
[ -n "$published" ] || { echo "changelog-check: no CHANGELOG.md on ${published_refs[*]} to compare against" >&2; exit 1; }

entries() {
  sed -nE '/^- /{s/ \(\[[0-9a-f]{7}\]\([^)]*\)\)$//;p;}' <<< "$1"
}

numbers() {
  sed -nE 's/.*\(#([0-9]+)\)$/\1/p' <<< "$1"
}

published_entries="$(entries "$published")"
published_numbers="$(numbers "$published_entries")"

conventional='^[A-Za-z]+(\([^)]*\))?!?: [^[:space:]]'
skipped='^(docs|style|test|ci|chore)(\([^)]*\))?: '
first_parent="$(git rev-list --first-parent --no-merges "$previous..HEAD")"
missing=()
inside_merges=()
listed=0

while IFS=$'\t' read -r sha subject; do
  [ -n "$sha" ] || continue
  [[ "$subject" =~ $skipped ]] && continue
  short="${sha[1,7]}"
  if grep -qF -- "[$short]" <<< "$notes"; then
    listed=$((listed + 1))
    continue
  fi
  reason="not in the notes"
  [[ "$subject" =~ $conventional ]] || reason="not a conventional commit, so git-cliff drops it"
  if grep -qx -- "$sha" <<< "$first_parent"; then
    missing+=("$short $subject ($reason)")
  else
    inside_merges+=("$short $subject ($reason)")
  fi
done < <(git log --no-merges --format='%H%x09%s' "$previous..HEAD")

if (( ${#inside_merges} > 0 )); then
  echo "changelog-check: inside merged branches, these commits will not reach the changelog either; read them, they block nothing:" >&2
  printf '  %s\n' "${inside_merges[@]}" >&2
fi

repeated=()
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  number="$(numbers "$entry")"
  if grep -qxF -- "$entry" <<< "$published_entries" \
    || { [ -n "$number" ] && grep -qxF -- "$number" <<< "$published_numbers"; }; then
    repeated+=("$entry")
  fi
done < <(entries "$notes")

: >"$scratch/head.md"
if git cat-file -e HEAD:CHANGELOG.md 2>/dev/null; then
  git show HEAD:CHANGELOG.md >"$scratch/head.md"
fi
"$splice" "$scratch/head.md" "$scratch/section.md" "$next" >"$scratch/generated.md"

versions_in() {
  sed -nE 's/^## \[([^]]+)\].*/\1/p' "$1"
}

section_of() {
  awk -v own="## [$2]" 'index($0, own) == 1 { inside = 1; print; next } /^## / { inside = 0 } inside' "$1"
}

released_on_another_line() {
  [ "${1%%.*}" != "$line_major" ] \
    && git rev-parse -q --verify "refs/tags/v$1^{commit}" >/dev/null \
    && ! git merge-base --is-ancestor "v$1" HEAD
}

line_major="${previous#v}"
line_major="${line_major%%.*}"

changed=()
for ref in "${published_refs[@]}"; do
  git cat-file -e "$ref:CHANGELOG.md" 2>/dev/null || continue
  git show "$ref:CHANGELOG.md" >"$scratch/published.md"
  while IFS= read -r version; do
    [ -n "$version" ] || continue
    [ "$ref" = HEAD ] && [ "$version" = "${next#v}" ] && continue
    released_on_another_line "$version" && continue
    section_of "$scratch/published.md" "$version" >"$scratch/before.md"
    section_of "$scratch/generated.md" "$version" >"$scratch/after.md"
    cmp -s "$scratch/before.md" "$scratch/after.md" || changed+=("$version, as it stands on $ref")
  done < <(versions_in "$scratch/published.md")
done

if (( ${#missing} == 0 && ${#repeated} == 0 && ${#changed} == 0 )); then
  echo "changelog-check: ${previous}..HEAD: ${listed} for the notes, all of them there, none already published, every published section kept."
  exit 0
fi

if (( ${#changed} > 0 )); then
  echo "changelog-check: writing ${next} would change sections already published; restore each from the ref it is named with:" >&2
  printf '  %s\n' "${changed[@]}" >&2
fi

if (( ${#missing} > 0 )); then
  echo "changelog-check: since ${previous}, these commits will not reach the changelog:" >&2
  printf '  %s\n' "${missing[@]}" >&2
fi
if (( ${#repeated} > 0 )); then
  echo "changelog-check: the notes repeat entries an earlier release already published:" >&2
  printf '  %s\n' "${repeated[@]}" >&2
fi
exit 1
