#!/bin/zsh
set -euo pipefail

tool="${0:A:h:h}/merge-method.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export GIT_AUTHOR_NAME=release-test GIT_AUTHOR_EMAIL=release-test@example.invalid
export GIT_COMMITTER_NAME=release-test GIT_COMMITTER_EMAIL=release-test@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

failed=0
no() { failed=1; print -u2 -- "merge-method: $1"; }

repo="$work/repository"
git init -q -b main "$repo"
cd "$repo"

change() {
  print -r -- "$1" >> "${2:-notes.txt}"
  git add -A
  git commit -q -m "$1"
}

squash_onto() {
  git checkout -q "$1"
  git merge -q --squash "$2" >/dev/null
  git commit -q -m "squash $2 into $1"
  git rev-parse HEAD
}

merge_onto() {
  git checkout -q "$1"
  git merge -q --no-ff -m "merge $2 into $1" "$2"
  git rev-parse HEAD
}

expect_classified() {
  local label=$1 expected=$2 got
  shift 2
  got="$(zsh "$tool" classify "$@")"
  [[ "$got" == "$expected"* ]] || no "$label: expected '$expected', got '$got'"
}

expect_verified() {
  local label=$1 expected=$2 got code=0
  shift 2
  got="$(zsh "$tool" verify "$@")" || code=$?
  [[ "$got" == "$expected"* ]] || no "$label: expected '$expected', got '$got'"
  if [[ "$expected" == squashed* ]]; then
    (( code == 1 )) || no "$label: a squash of history exited $code rather than 1"
  else
    (( code == 0 )) || no "$label: exited $code rather than 0"
  fi
}

change "the first release"
git tag v1.0.0
git branch develop
git checkout -q -b release/1.0.1
change "release fix" release.txt

git checkout -q -b fix/linear develop
change "a linear fix" fix.txt
base="$(git rev-parse develop)"
expect_classified "a linear fix" "any method" fix/linear "$base" fix/linear
squashed="$(squash_onto develop fix/linear)"
expect_verified "a squashed linear fix" "kept:" fix/linear "$squashed" fix/linear

git checkout -q -b fix/updated "$base"
change "an updated fix" updated.txt
merge_onto fix/updated develop >/dev/null
base="$(git rev-parse develop)"
expect_classified "a fix updated from its base" "any method" fix/updated "$base" fix/updated
squashed="$(squash_onto develop fix/updated)"
expect_verified "a squashed fix updated from its base" "kept:" fix/updated "$squashed" fix/updated

git checkout -q -b fix/pulled develop
change "a fix pushed from one machine" pulled.txt
git checkout -q -b scratch/other-machine
change "the same fix pushed from another" pulled-elsewhere.txt
git checkout -q fix/pulled
change "the first machine carries on" pulled-again.txt
git merge -q --no-ff -m "Merge branch 'fix/pulled' of origin into fix/pulled" scratch/other-machine
git branch -q -D scratch/other-machine
base="$(git rev-parse develop)"
expect_classified "a fix that pulled its own remote" "any method" fix/pulled "$base" fix/pulled
squashed="$(squash_onto develop fix/pulled)"
expect_verified "a squashed fix that pulled its own remote" "kept:" fix/pulled "$squashed" fix/pulled

git checkout -q main
change "a commit main is about to release" only-main.txt
merge_onto develop main >/dev/null
git checkout -q -b fix/sync-main release/1.0.1
git merge -q --no-ff -m "merge main into release/1.0.1" main
base="$(git rev-parse release/1.0.1)"
expect_classified "main synced into a release from a fix branch" "merge commit:" fix/sync-main "$base" fix/sync-main
[[ "$(zsh "$tool" classify fix/sync-main "$base" fix/sync-main)" == *"main already holds" ]] \
  || no "main synced into a release does not name main"
squashed="$(squash_onto release/1.0.1 fix/sync-main)"
expect_verified "main squashed into a release" "squashed:" fix/sync-main "$squashed" fix/sync-main

expect_classified "a fork's branch named main" "any method" someone:main develop develop

git checkout -q -b fix/cut-from-main main
change "a fix cut from main for a release" cut.txt
expect_classified "a release fix cut from main" "merge commit: it brings in" fix/cut-from-main release/1.0.1 fix/cut-from-main

git checkout -q -b fix/foreign release/1.0.1
change "a fix that took develop in" foreign.txt
git merge -q --no-ff -m "merge develop into a release fix" develop
expect_classified "a release fix that took develop in" "merge commit: it brings in" fix/foreign release/1.0.1 fix/foreign
[[ "$(zsh "$tool" classify fix/foreign release/1.0.1 fix/foreign)" == *"develop already holds" ]] \
  || no "a release fix that took develop in does not name develop"

for line in release/9.9.9 merge/9.9.9-into-develop milestone/theme main master develop; do
  expect_classified "a $line head" "merge commit: $line is a line" "$line" develop develop
done

git checkout -q -b release/1.0.2 main
change "a linear release" release-2.txt
git tag v1.0.2
squashed="$(squash_onto main release/1.0.2)"
expect_verified "a release squashed into main" "squashed:" release/1.0.2 "$squashed" release/1.0.2
! git merge-base --is-ancestor v1.0.2 main || no "the squash kept the tag reachable, so the fixture shows nothing"

git checkout -q -b merge/1.0.2-into-develop develop
git merge -q --no-ff -m "merge 1.0.2 into develop" release/1.0.2
merged="$(merge_onto develop merge/1.0.2-into-develop)"
expect_verified "a merge-back kept with a merge commit" "kept:" merge/1.0.2-into-develop "$merged" merge/1.0.2-into-develop
git merge-base --is-ancestor v1.0.2 develop || no "the merge commit did not keep the tag reachable"

git checkout -q -b release/1.0.3 release/1.0.2
change "a third release" release-3.txt
git tag v1.0.3
git checkout -q -b merge/1.0.3-into-develop develop
git merge -q --no-ff -m "merge 1.0.3 into develop" release/1.0.3
squashed="$(squash_onto develop merge/1.0.3-into-develop)"
expect_verified "a merge-back squashed into develop" "squashed:" merge/1.0.3-into-develop "$squashed" merge/1.0.3-into-develop

change "work that landed after the squash" release-3.txt
before_repair="$(git rev-parse 'HEAD^{tree}')"
git merge -q -s ours --no-ff -m "repair the squashed merge-back" merge/1.0.3-into-develop
[[ "$(git rev-parse 'HEAD^{tree}')" == "$before_repair" ]] || no "the repair changed the tree"
git merge-base --is-ancestor v1.0.3 develop || no "the repair did not make the tag reachable"

for arguments in "" "classify" "classify fix/x HEAD" "verify fix/x HEAD" "sideways a b c" "classify fix/x no-such-commit HEAD"; do
  code=0
  zsh "$tool" ${(z)arguments} >/dev/null 2>&1 || code=$?
  (( code == 2 )) || no "'$arguments' exited $code rather than 2"
done

(( failed == 0 )) || exit 1
print -- "merge-method: ok"
