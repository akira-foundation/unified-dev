#!/bin/zsh
set -euo pipefail

real_config="${1:-cliff.toml}"
real_config="${real_config:A}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

command -v git-cliff >/dev/null || { echo "excused-feature: git-cliff is not installed" >&2; exit 1; }

export GIT_AUTHOR_NAME=release-test GIT_AUTHOR_EMAIL=release-test@example.invalid
export GIT_COMMITTER_NAME=release-test GIT_COMMITTER_EMAIL=release-test@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_API_URL=http://127.0.0.1:9
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

subject='feat(preview): seed a scenario for the quick search panel'
body=$'\n\nTwo scratch projects with live and archived workspaces.\n\nRefs #688'
cherry_picked="${subject}${body}"$'\n\n(cherry picked from commit fa9cad057dadc5ae8b269a908e5ffa0b760198a9)'
original="${subject}${body}"
other_pick="${subject}${body}"$'\n\n(cherry picked from commit 0000000000000000000000000000000000000000)'

repository_with() {
  local repo
  repo="$(mktemp -d "$work/repository.XXXXXX")" && [ -d "$repo" ] || return 1
  git init -q -b main "$repo"
  git -C "$repo" commit -q --allow-empty -m "feat: the first release"
  git -C "$repo" tag v1.3.0
  git -C "$repo" commit -q --allow-empty -m "fix: an ordinary fix"
  git -C "$repo" commit -q --allow-empty -m "$1"
  print -r -- "$repo"
}

bumped() {
  git-cliff --offline --config "$1" --repository "$2" --use-branch-tags --bumped-version 2>/dev/null
}

notes() {
  git-cliff --offline --config "$1" --repository "$2" --use-branch-tags --unreleased --strip all 2>/dev/null
}

verdict() {
  local config="$1" repo version

  repo="$(repository_with "$cherry_picked")" || return 1
  version="$(bumped "$config" "$repo")"
  [ "$version" = v1.3.1 ] \
    || { echo "the 1.3.1 cherry-pick of fa9cad05 bumps to ${version} rather than v1.3.1"; return 1; }
  ! grep -q 'quick search panel' <<< "$(notes "$config" "$repo")" \
    || { echo "the 1.3.1 cherry-pick of fa9cad05 is still in the notes"; return 1; }

  repo="$(repository_with "$original")" || return 1
  version="$(bumped "$config" "$repo")"
  [ "$version" = v1.4.0 ] \
    || { echo "the original fa9cad05 on develop bumps to ${version} rather than v1.4.0"; return 1; }
  grep -q 'Seed a scenario for the quick search panel' <<< "$(notes "$config" "$repo")" \
    || { echo "the original fa9cad05 on develop is missing from the notes"; return 1; }

  repo="$(repository_with "$other_pick")" || return 1
  version="$(bumped "$config" "$repo")"
  [ "$version" = v1.4.0 ] \
    || { echo "a cherry-pick of another commit with the same subject bumps to ${version} rather than v1.4.0"; return 1; }
}

licence_subject='feat(app): read a shipped licence as headings, paragraphs and links'
licence_commit="${licence_subject}"$'\n\nA plain text licence is left exactly as it was.\n\nRefs #754'

licence_verdict() {
  local config="$1" repo version listed

  repo="$(repository_with "$licence_commit")" || return 1
  version="$(bumped "$config" "$repo")"
  [ "$version" = v1.3.1 ] \
    || { echo "the licence reading of #754 bumps to ${version} rather than v1.3.1"; return 1; }
  listed="$(notes "$config" "$repo")"
  grep -q 'Read a shipped licence as headings, paragraphs and links' <<< "$listed" \
    || { echo "the licence reading of #754 is missing from the notes"; return 1; }
  ! grep -q 'Features' <<< "$listed" \
    || { echo "the licence reading of #754 is still listed as a feature"; return 1; }
}

without() {
  grep -v "$1" "$2"
}

verdict "$real_config" || { echo "excused-feature: failed" >&2; exit 1; }
licence_verdict "$real_config" || { echo "excused-feature: failed" >&2; exit 1; }

without 'seed a scenario for the quick search panel' "$real_config" > "$work/broken.toml"
if verdict "$work/broken.toml" > /dev/null; then
  echo "excused-feature: did not notice the quick search excuse removed" >&2
  exit 1
fi

without 'read a shipped licence' "$real_config" > "$work/broken.toml"
if licence_verdict "$work/broken.toml" > /dev/null; then
  echo "excused-feature: did not notice the licence excuse removed" >&2
  exit 1
fi

echo "excused-feature: only the 1.3.1 cherry-pick of fa9cad05 and the 1.3.2 licence reading are excused; the original fa9cad05 on develop is still a feature."
