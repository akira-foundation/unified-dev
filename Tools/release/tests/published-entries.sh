#!/bin/zsh
set -euo pipefail

root="${0:A:h:h:h:h}"
real_config="${1:-$root/cliff.toml}"
real_config="${real_config:A}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fail() {
  echo "published-entries: $1" >&2
  exit 1
}

command -v git-cliff >/dev/null || fail "git-cliff is not installed"

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_API_URL=http://127.0.0.1:9
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

range=v1.3.3..8b286355556d0e7be6d594572280424cf9cfa00d
quick_search_scenario=fa9cad057dadc5ae8b269a908e5ffa0b760198a9

remote_value() {
  sed -nE "/^\[remote\.github\]/,\$ s/^$1 = \"([^\"]+)\"\$/\\1/p" "$real_config"
}

commits="$work/commits.git"
git clone -q --bare --filter=tree:0 "https://github.com/$(remote_value owner)/$(remote_value repo).git" "$commits" \
  || fail "could not clone the commits of the 1.4.0 range"

entries() {
  sed -nE '/^- /{s/ \(\[[0-9a-f]{7}\]\([^)]*\)\)$//;p;}'
}

awk '/^## \[/ { inside = /^## \[1\.[0-3]\./ } inside' "$root/CHANGELOG.md" | entries | sort -u > "$work/published"
[ -s "$work/published" ] || fail "CHANGELOG.md has no section before 1.4.0 to compare against"

verdict() {
  local notes repeated doubled
  notes="$(git-cliff --offline --config "$1" --repository "$commits" --use-branch-tags --tag v1.4.0 --strip all "$range" 2>/dev/null)" \
    || { echo "git-cliff could not write the notes of $range"; return 1; }
  repeated="$(entries <<< "$notes" | sort -u | comm -12 - "$work/published")"
  [ -z "$repeated" ] || { print -r -- "the 1.4.0 notes repeat what an earlier release published:"$'\n'"$repeated"; return 1; }
  doubled="$(entries <<< "$notes" | sort | uniq -d)"
  [ -z "$doubled" ] || { print -r -- "the 1.4.0 notes list an entry twice:"$'\n'"$doubled"; return 1; }
  grep -qF -- "/commit/$quick_search_scenario" <<< "$notes" \
    || { echo "fa9cad05 is missing from the 1.4.0 notes, and 1.3.1 did not list it"; return 1; }
}

verdict "$real_config" || fail "failed"

git -C "$commits" rev-list "$range" > "$work/range"
sed -nE 's/^  \{ sha = "([0-9a-f]{40})", skip = true \},$/\1/p' "$real_config" | grep -xFf "$work/range" > "$work/skipped" \
  || fail "cliff.toml skips no commit of $range"
while IFS= read -r skipped; do
  grep -vF -- "$skipped" "$real_config" > "$work/without-rule.toml"
  if verdict "$work/without-rule.toml" > /dev/null; then fail "did not notice the rule for $skipped removed"; fi
done < "$work/skipped"

sed "s/^commit_parsers = \[/&{ sha = \"$quick_search_scenario\", skip = true },/" "$real_config" > "$work/scenario-skipped.toml"
if verdict "$work/scenario-skipped.toml" > /dev/null; then fail "did not notice fa9cad05 skipped"; fi

echo "published-entries: the 1.4.0 notes repeat nothing published before 1.4.0, list nothing twice and still list fa9cad05."
