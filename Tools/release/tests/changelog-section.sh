#!/bin/zsh
set -euo pipefail

root="${0:A:h}/../../.."
splice="$root/Tools/release/changelog-section.sh"
workflow="$root/.github/workflows/release.yml"
real_config="${1:-$root/cliff.toml}"
real_config="${real_config:A}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

command -v git-cliff >/dev/null || { echo "changelog-section test: git-cliff is not installed" >&2; exit 1; }

export GIT_AUTHOR_NAME=release-test GIT_AUTHOR_EMAIL=release-test@example.invalid
export GIT_COMMITTER_NAME=release-test GIT_COMMITTER_EMAIL=release-test@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_API_URL=http://127.0.0.1:9
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

fail() {
  echo "changelog-section test: $1" >&2
  exit 1
}

clock=1767225600

commit() {
  clock=$((clock + 60))
  GIT_AUTHOR_DATE="@$clock" GIT_COMMITTER_DATE="@$clock" git -C "$1" commit -q --allow-empty -m "$2"
}

cliff() {
  git-cliff --offline --config "$real_config" --repository "$repo" --use-branch-tags "$@" 2>/dev/null
}

without_section() {
  awk -v own="## [$2]" '/^## / { inside = index($0, own) == 1 } !inside' "$1"
}

repo="$(mktemp -d "$work/repository.XXXXXX")"
git init -q -b release/1.2.1 "$repo"
commit "$repo" "feat: the first release"
git -C "$repo" tag v1.2.0
commit "$repo" "fix(composer): show the version each Claude alias runs (#515)"
commit "$repo" "fix(bridge): answer the orchestrator once (#516)"
git -C "$repo" tag v1.2.1
cliff --output "$repo/CHANGELOG.md"
sed -i.bak -e '/(#516)/d' -e 's/Show the version each Claude alias runs/Show which version each Claude alias runs, corrected by hand/' "$repo/CHANGELOG.md"
rm "$repo/CHANGELOG.md.bak"
grep -q 'corrected by hand' "$repo/CHANGELOG.md" || fail "the fixture did not take the hand correction"
git -C "$repo" add CHANGELOG.md
commit "$repo" "docs(changelog): correct the 1.2.1 section by hand"
cp "$repo/CHANGELOG.md" "$work/before.md"

commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
git -C "$repo" tag v1.3.0

cliff --current --strip header >"$work/section.md"
"$splice" "$work/before.md" "$work/section.md" v1.3.0 >"$work/after.md" || fail "the section of v1.3.0 was refused"

without_section "$work/after.md" 1.3.0 >"$work/after-without-new.md"
cmp -s "$work/after-without-new.md" "$work/before.md" \
  || fail "writing v1.3.0 changed what was already there: $(diff "$work/before.md" "$work/after-without-new.md" || true)"
grep -q 'corrected by hand' "$work/after.md" || fail "the hand correction of 1.2.1 was lost"
! grep -q '(#516)' "$work/after.md" || fail "the entry removed by hand came back"

[ "$(grep -c '^## \[1.3.0\]' "$work/after.md")" -eq 1 ] || fail "the 1.3.0 section is not there exactly once"
[ "$(grep -c '^# Changelog' "$work/after.md")" -eq 1 ] || fail "the file header is not there exactly once"
[ "$(grep -c '(#560)' "$work/after.md")" -eq 1 ] || fail "the 1.3.0 entry is not there exactly once"
first_section="$(grep -m1 '^## ' "$work/after.md")"
[[ "$first_section" == "## [1.3.0]"* ]] || fail "the new section is not the first one: $first_section"
cliff --output "$work/regenerated.md"
cmp -s "$work/regenerated.md" "$work/after.md" && fail "a full regeneration gives the same file, so this fixture proves nothing"
grep -q 'corrected by hand' "$work/regenerated.md" && fail "a full regeneration keeps the hand correction, so this fixture proves nothing"

"$splice" "$work/after.md" "$work/section.md" v1.3.0 >"$work/again.md"
cmp -s "$work/again.md" "$work/after.md" || fail "writing v1.3.0 a second time changed the file"

print -r -- "## [1.3.0](https://example.invalid) (2026-01-01)"$'\n\n'"### Bug Fixes"$'\n\n'"- moved tag"$'\n' >"$work/moved.md"
"$splice" "$work/after.md" "$work/moved.md" v1.3.0 >"$work/moved-after.md"
[ "$(grep -c '^## \[1.3.0\]' "$work/moved-after.md")" -eq 1 ] || fail "a rerun after a moved tag left two 1.3.0 sections"
grep -q 'moved tag' "$work/moved-after.md" || fail "a rerun after a moved tag kept the old 1.3.0 section"
without_section "$work/moved-after.md" 1.3.0 | cmp -s - "$work/before.md" || fail "a rerun after a moved tag changed another section"

: >"$work/empty.md"
"$splice" "$work/before.md" "$work/empty.md" v1.3.0 | cmp -s - "$work/before.md" || fail "a version with no entries changed the file"

print -r -- "- an entry with no heading" >"$work/headless.md"
if "$splice" "$work/before.md" "$work/headless.md" v1.3.0 >/dev/null 2>&1; then fail "a section with no version heading was written"; fi

commit "$repo" "fix(bridge): answer the orchestrator twice (#561)"
git -C "$repo" tag v1.3.1-rc.1
cliff --current --strip header >"$work/candidate-section.md"
"$splice" "$work/after.md" "$work/candidate-section.md" v1.3.1-rc.1 >"$work/candidate.md"
sed -i.bak 's/Answer the orchestrator twice/Answer the orchestrator twice, corrected by hand/' "$work/candidate.md"
rm "$work/candidate.md.bak"
"$splice" "$work/candidate.md" "$work/candidate-section.md" v1.3.1 >"$work/promoted.md" 2>"$work/promoted.log" \
  || fail "a stable tag on its candidate's commit was refused: $(cat "$work/promoted.log")"
cmp -s "$work/promoted.md" "$work/candidate.md" \
  || fail "a stable tag on its candidate's commit rewrote the candidate's section: $(diff "$work/candidate.md" "$work/promoted.md" || true)"

{
  sed '/^## /,$d' "$work/before.md"
  print -r -- "## [1.3.0-beta.1](https://example.invalid) (2026-01-01)"
  print
  print -r -- "- the beta, corrected by hand"
  print
  sed -n '/^## /,$p' "$work/before.md"
} >"$work/with-beta.md"
"$splice" "$work/with-beta.md" "$work/section.md" v1.3.0 >"$work/after-beta.md"
without_section "$work/after-beta.md" 1.3.0 | cmp -s - "$work/with-beta.md" || fail "writing 1.3.0 touched the section of its beta"

sed '/^## /,$d' "$work/before.md" >"$work/header-only.md"
"$splice" "$work/header-only.md" "$work/section.md" v1.3.0 >"$work/first-section.md"
cmp -s "$work/first-section.md" <(cat "$work/header-only.md" "$work/section.md") || fail "the first section of a changelog was not written below its header"

cat "$work/section.md" "$work/section.md" >"$work/two-versions.md"
if "$splice" "$work/before.md" "$work/two-versions.md" v1.3.0 >/dev/null 2>&1; then fail "a section holding two versions was written"; fi
if output="$("$splice" "$work/no-such-file.md" "$work/section.md" v1.3.0 2>&1)"; then fail "a missing changelog was treated as empty"; fi
[[ "$output" == *"no changelog at $work/no-such-file.md"* ]] || fail "the missing changelog is not named: $output"

interpreter="$(head -1 "$splice")"
[[ "$interpreter" == *bash* ]] || fail "the changelog job runs on ubuntu, which has no zsh, and changelog-section.sh asks for: $interpreter"

generate="$(grep -nE '^ +git-cliff .*changelog-section\.md' "$workflow" || true)"
[ -n "$generate" ] || fail "release.yml does not generate the section of the new version"
[[ "$generate" == *"--current"* && "$generate" == *"--strip header"* ]] || fail "release.yml generates more than the new version's section: $generate"
grep -qE 'changelog-section\.sh"? CHANGELOG\.md "[^"]*changelog-section\.md" "\$\{TAG_NAME\}"' "$workflow" \
  || fail "release.yml does not write the tag's own section into the branch's CHANGELOG.md"
if grep -E '^ +git-cliff ' "$workflow" | grep -qE -- '(-o|--output|--prepend)[ =]'; then fail "release.yml still has git-cliff write a file of its own"; fi
grep -qxF '          cp Tools/release/changelog-section.sh "${RUNNER_TEMP}/changelog-section.sh"' "$workflow" \
  || fail "release.yml does not keep the tagged commit's changelog-section.sh for after the branch checkout"
written="$(grep -nF '"${RUNNER_TEMP}/changelog-section.sh" CHANGELOG.md' "$workflow" | cut -d: -f1)"
[ -n "$written" ] && sed -n "$((written + 1))p" "$workflow" | grep -qxF '          cp "${RUNNER_TEMP}/CHANGELOG.md" CHANGELOG.md' \
  || fail "release.yml does not put the written changelog back in place before committing it"

echo "changelog-section: a hand-corrected section survives a new version, which enters once, and release.yml writes nothing else."
