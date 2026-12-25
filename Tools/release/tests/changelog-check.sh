#!/bin/zsh
set -euo pipefail

root="${0:A:h}/../../.."
check="$root/Tools/release/changelog-check.sh"
splice="$root/Tools/release/changelog-section.sh"
real_config="${1:-$root/cliff.toml}"
real_config="${real_config:A}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

command -v git-cliff >/dev/null || { echo "changelog-check test: git-cliff is not installed" >&2; exit 1; }

export GIT_AUTHOR_NAME=release-test GIT_AUTHOR_EMAIL=release-test@example.invalid
export GIT_COMMITTER_NAME=release-test GIT_COMMITTER_EMAIL=release-test@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_API_URL=http://127.0.0.1:9
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

clock=1767225600

commit() {
  clock=$((clock + 60))
  GIT_AUTHOR_DATE="@$clock" GIT_COMMITTER_DATE="@$clock" git -C "$1" commit -q --allow-empty -m "$2"
}

released_repository() {
  repo="$(mktemp -d "$work/repository.XXXXXX")"
  git init -q -b develop "$repo"
  commit "$repo" "feat: the first release"
  git -C "$repo" tag v1.2.0
  git -C "$repo" checkout -q -b release/1.2.1
  commit "$repo" "fix(composer): show the version each Claude alias runs (#515)"
  git -C "$repo" tag v1.2.1
  git-cliff --offline --config "$real_config" --repository "$repo" --use-branch-tags --output "$repo/CHANGELOG.md" 2>/dev/null
  git -C "$repo" add CHANGELOG.md
  commit "$repo" "chore(changelog): v1.2.1"
  git -C "$repo" checkout -q develop
}

merged_back() {
  clock=$((clock + 60))
  GIT_AUTHOR_DATE="@$clock" GIT_COMMITTER_DATE="@$clock" \
    git -C "$1" merge -q --no-ff -m "Merge pull request #529 from example/chore/merge-back-v1.2.1" release/1.2.1
}

run_check() {
  "$check" "$1" "${2:-$real_config}" 2>&1
}

fail() {
  echo "changelog-check test: $1" >&2
  exit 1
}

released_repository
merged_back "$repo"
commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
commit "$repo" "docs: say how a release is cut (#561)"
output="$(run_check "$repo")" || fail "a clean range was refused: $output"
[[ "$output" == *"v1.2.1..HEAD: 1 for the notes"* ]] || fail "a clean range did not count its one entry: $output"

released_repository
merged_back "$repo"
commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
commit "$repo" "Run Antigravity CLI agents over ACP (#630)"
if output="$(run_check "$repo")"; then fail "an unconventional squash subject went through: $output"; fi
[[ "$output" == *"Run Antigravity CLI agents over ACP (#630) (not a conventional commit"* ]] \
  || fail "the unconventional subject is not named: $output"
[[ "$output" != *"(#560)"* ]] || fail "a conventional entry was reported: $output"

released_repository
commit "$repo" "fix(composer): show the version each Claude alias runs (#515)"
merged_back "$repo"
if output="$(run_check "$repo")"; then fail "a fix already published in 1.2.1 went through again: $output"; fi
[[ "$output" == *"repeat entries an earlier release already published"* && "$output" == *"(#515)"* ]] \
  || fail "the repeated fix is not named: $output"

released_repository
commit "$repo" "fix(composer): show which version each Claude alias runs (#515)"
merged_back "$repo"
if output="$(run_check "$repo")"; then fail "a reworded copy of a published fix went through: $output"; fi
[[ "$output" == *"(#515)"* ]] || fail "the reworded copy is not named by its number: $output"

released_repository
merged_back "$repo"
commit "$repo" "chore!: drop the old settings file (#570)"
output="$(run_check "$repo")" || fail "a breaking chore listed in the notes was refused: $output"
[[ "$output" == *"v1.2.1..HEAD: 1 for the notes"* ]] || fail "a breaking chore was not counted: $output"

released_repository
merged_back "$repo"
git -C "$repo" checkout -q -b feat/readme
commit "$repo" "Bring the README in line with the pattern"
git -C "$repo" checkout -q develop
clock=$((clock + 60))
GIT_AUTHOR_DATE="@$clock" GIT_COMMITTER_DATE="@$clock" \
  git -C "$repo" merge -q --no-ff -m "Merge pull request #440 from example/feat/readme" feat/readme
output="$(run_check "$repo")" || fail "a commit inside a merged branch blocked the release: $output"
[[ "$output" == *"inside merged branches"*"Bring the README in line with the pattern (not a conventional commit"* ]] \
  || fail "the commit inside the merge is not named: $output"

released_repository
merged_back "$repo"
commit "$repo" "revert: undo the orchestrator change (#563)"
commit "$repo" "Feat: a capitalised type git-cliff still keeps (#564)"
output="$(run_check "$repo")" || fail "a subject git-cliff keeps under Other was reported as dropped: $output"
[[ "$output" == *"v1.2.1..HEAD: 2 for the notes"* ]] || fail "the two kept subjects were not counted: $output"

repo="$(mktemp -d "$work/repository.XXXXXX")"
git init -q -b develop "$repo"
commit "$repo" "feat: the first release"
git -C "$repo" tag v1.2.0
commit "$repo" "fix: a fix after it (#600)"
if output="$(run_check "$repo")"; then fail "a range with no published changelog to compare against went through: $output"; fi
[[ "$output" == *"no CHANGELOG.md"* ]] || fail "the missing changelog is not named: $output"

unreadable_config="$work/unreadable.toml"
print -r -- "this is not toml [" > "$unreadable_config"
released_repository
merged_back "$repo"
if output="$(run_check "$repo" "$unreadable_config")"; then fail "a git-cliff that wrote no notes went through: $output"; fi
[[ "$output" == *"git-cliff could not write the notes"* ]] || fail "the git-cliff failure is not named: $output"
[[ "$output" == *"expected \`=\`"* ]] || fail "what git-cliff said is not shown: $output"

skipping_features="$work/skipping-features.toml"
sed 's/{ message = "^feat", group = "Features" }/{ message = "^feat", group = "Features", skip = true }/' "$real_config" > "$skipping_features"
released_repository
merged_back "$repo"
commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
if output="$(run_check "$repo" "$skipping_features")"; then fail "a conventional entry missing from the notes went through: $output"; fi
[[ "$output" == *"(#560) (not in the notes)"* ]] || fail "the entry missing from the notes is not named: $output"

released_repository
origin="$(mktemp -d "$work/origin.XXXXXX")"
git init -q --bare "$origin"
git -C "$repo" remote add origin "$origin"
git -C "$repo" push -q origin release/1.2.1:main
git -C "$repo" update-ref -d refs/remotes/origin/main
commit "$repo" "fix(composer): show the version each Claude alias runs (#515)"
if output="$(run_check "$repo")"; then fail "a fix published only on origin/main went through again: $output"; fi
[[ "$output" == *"(#515)"* ]] || fail "the fix published on origin/main is not named: $output"

released_repository
merged_back "$repo"
git -C "$repo" remote add origin "$work/no-such-origin"
if output="$(run_check "$repo")"; then fail "an origin that cannot be fetched went through: $output"; fi
[[ "$output" == *"could not fetch origin/main"* ]] || fail "the failed fetch is not named: $output"

released_repository
merged_back "$repo"
commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
git -C "$repo" tag v1.3.0-beta.1
commit "$repo" "fix(bridge): answer the orchestrator once (#562)"
output="$(run_check "$repo")" || fail "a range after a prerelease tag was refused: $output"
[[ "$output" == *"v1.3.0-beta.1..HEAD: 1 for the notes"* ]] || fail "the prerelease tag is not where the range starts: $output"

corrected_on_main() {
  released_repository
  git -C "$repo" checkout -q release/1.2.1
  sed -i.bak 's/Show the version each Claude alias runs/Show which version each Claude alias runs, corrected by hand/' "$repo/CHANGELOG.md"
  rm "$repo/CHANGELOG.md.bak"
  git -C "$repo" add CHANGELOG.md
  commit "$repo" "docs(changelog): correct the 1.2.1 section by hand"
  git -C "$repo" checkout -q develop
  origin="$(mktemp -d "$work/origin.XXXXXX")"
  git init -q --bare "$origin"
  git -C "$repo" remote add origin "$origin"
  git -C "$repo" push -q origin release/1.2.1:main
  merged_back "$repo"
}

corrected_on_main
commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
output="$(run_check "$repo")" || fail "a hand correction published on origin/main and kept on HEAD was refused: $output"
[[ "$output" == *"every published section kept"* ]] || fail "the kept sections are not reported: $output"

corrected_on_main
git-cliff --offline --config "$real_config" --repository "$repo" --use-branch-tags --output "$repo/CHANGELOG.md" 2>/dev/null
git -C "$repo" add CHANGELOG.md
commit "$repo" "chore(changelog): v1.2.1"
commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
if output="$(run_check "$repo")"; then fail "a regenerated changelog that undid a published hand correction went through: $output"; fi
[[ "$output" == *"would change sections already published"* && "$output" == *"1.2.1, as it stands on origin/main"* ]] \
  || fail "the published section the regeneration changed is not named: $output"
[[ "$output" != *"1.2.0, as it stands"* ]] || fail "an untouched section was reported: $output"

corrected_on_main
sed -i.bak '/^## \[1.2.1\]/,$d' "$repo/CHANGELOG.md"
rm "$repo/CHANGELOG.md.bak"
git -C "$repo" add CHANGELOG.md
commit "$repo" "docs(changelog): drop a section"
if output="$(run_check "$repo")"; then fail "a changelog that dropped a published section went through: $output"; fi
[[ "$output" == *"1.2.1, as it stands on origin/main"* ]] || fail "the dropped section is not named: $output"

corrected_on_main
git -C "$repo" checkout -q -b next-major release/1.2.1
commit "$repo" "feat!: the next major (#590)"
git -C "$repo" tag v2.0.0
git-cliff --offline --config "$real_config" --repository "$repo" --use-branch-tags --current --strip header 2>/dev/null >"$work/next-section.md"
"$splice" "$repo/CHANGELOG.md" "$work/next-section.md" v2.0.0 >"$work/major.md"
cp "$work/major.md" "$repo/CHANGELOG.md"
git -C "$repo" add CHANGELOG.md
commit "$repo" "chore(changelog): v2.0.0"
git -C "$repo" push -q origin next-major:main
git -C "$repo" checkout -q develop
commit "$repo" "fix(bridge): answer the orchestrator once (#562)"
git --git-dir "$origin" show main:CHANGELOG.md | grep -q '^## \[2.0.0\]' || fail "the fixture published no 2.0.0 section on main"
output="$(run_check "$repo")" || fail "a maintenance line was refused for not carrying a later major's section: $output"
[[ "$output" == *"every published section kept"* ]] || fail "the maintenance line did not keep its sections: $output"

corrected_on_main
git -C "$repo" checkout -q -b hotfix release/1.2.1
commit "$repo" "fix(bridge): answer the orchestrator once (#580)"
git -C "$repo" tag v1.2.2
git-cliff --offline --config "$real_config" --repository "$repo" --use-branch-tags --current --strip header 2>/dev/null >"$work/next-section.md"
"$splice" "$repo/CHANGELOG.md" "$work/next-section.md" v1.2.2 >"$work/hotfix.md"
cp "$work/hotfix.md" "$repo/CHANGELOG.md"
git -C "$repo" add CHANGELOG.md
commit "$repo" "chore(changelog): v1.2.2"
git -C "$repo" push -q origin hotfix:main
git -C "$repo" checkout -q develop
commit "$repo" "feat(bridge)!: let any workspace reach another orchestrator (#560)"
if output="$(run_check "$repo")"; then fail "a hotfix published on main and never merged back went through: $output"; fi
[[ "$output" == *"1.2.2, as it stands on origin/main"* ]] || fail "the hotfix section missing from HEAD is not named: $output"

released_repository
merged_back "$repo"
commit "$repo" "feat(bridge): let any workspace reach another orchestrator (#560)"
git -C "$repo" tag v1.3.0
git-cliff --offline --config "$real_config" --repository "$repo" --use-branch-tags --current --strip header 2>/dev/null >"$work/next-section.md"
"$splice" "$repo/CHANGELOG.md" "$work/next-section.md" v1.3.0 >"$work/first-run.md"
cp "$work/first-run.md" "$repo/CHANGELOG.md"
git -C "$repo" add CHANGELOG.md
commit "$repo" "chore(changelog): v1.3.0"
git -C "$repo" tag -d v1.3.0 >/dev/null
commit "$repo" "fix(bridge): answer the orchestrator once (#562)"
output="$(run_check "$repo")" || fail "an unpublished tag moved after its first run was refused: $output"
[[ "$output" == *"every published section kept"* ]] || fail "the moved tag's rerun did not pass cleanly: $output"

zsh "$root/Tools/release/tests/published-entries.sh" "$real_config"

echo "changelog-check: an unconventional subject, an entry already published and a published section changed by a generation are all refused, and a clean range passes."
