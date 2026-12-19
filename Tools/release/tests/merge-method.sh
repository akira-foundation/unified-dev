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

git checkout -q main
change "a commit only main holds" only-main.txt
git checkout -q -b fix/sync-main release/1.0.1
git merge -q --no-ff -m "merge main into release/1.0.1" main
base="$(git rev-parse release/1.0.1)"
expect_classified "main synced into a release from a fix branch" "merge commit:" fix/sync-main "$base" fix/sync-main
squashed="$(squash_onto release/1.0.1 fix/sync-main)"
expect_verified "main squashed into a release" "squashed:" fix/sync-main "$squashed" fix/sync-main

git checkout -q -b fix/foreign release/1.0.1
change "a fix that took develop in" foreign.txt
git merge -q --no-ff -m "merge develop into a release fix" develop
expect_classified "a release fix that took develop in" "merge commit:" fix/foreign release/1.0.1 fix/foreign

git checkout -q -b release/1.0.2 main
change "a linear release" release-2.txt
base="$(git rev-parse main)"
expect_classified "a release branch" "merge commit: release/1.0.2" release/1.0.2 "$base" release/1.0.2
squashed="$(squash_onto main release/1.0.2)"
expect_verified "a release squashed into main" "squashed:" release/1.0.2 "$squashed" release/1.0.2

git checkout -q -b merge/1.0.2-into-develop develop
git merge -q --no-ff -m "merge main into develop" main
base="$(git rev-parse develop)"
expect_classified "a merge-back branch" "merge commit: merge/1.0.2-into-develop" merge/1.0.2-into-develop "$base" merge/1.0.2-into-develop
merged="$(merge_onto develop merge/1.0.2-into-develop)"
expect_verified "a merge-back kept with a merge commit" "kept:" merge/1.0.2-into-develop "$merged" merge/1.0.2-into-develop
git merge-base --is-ancestor v1.0.0 develop || no "the merge commit did not keep the tag reachable"

git checkout -q main
change "a second release" second.txt
git checkout -q -b merge/again develop
git merge -q --no-ff -m "merge main into develop again" main
squashed="$(squash_onto develop merge/again)"
expect_verified "a merge-back squashed into develop" "squashed:" merge/again "$squashed" merge/again

for arguments in "" "classify" "classify fix/x HEAD" "verify fix/x HEAD" "sideways a b c" "classify fix/x no-such-commit HEAD"; do
  code=0
  zsh "$tool" ${(z)arguments} >/dev/null 2>&1 || code=$?
  (( code == 2 )) || no "'$arguments' exited $code rather than 2"
done

(( failed == 0 )) || exit 1
print -- "merge-method: ok"
