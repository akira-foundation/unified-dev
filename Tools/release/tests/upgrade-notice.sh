#!/bin/zsh
set -euo pipefail

real_config="${1:-cliff.toml}"
real_config="${real_config:A}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

command -v git-cliff >/dev/null || { echo "upgrade-notice: git-cliff is not installed" >&2; exit 1; }

export GIT_AUTHOR_NAME=release-test GIT_AUTHOR_EMAIL=release-test@example.invalid
export GIT_COMMITTER_NAME=release-test GIT_COMMITTER_EMAIL=release-test@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_API_URL=http://127.0.0.1:9
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

priority_commit=$'fix(agent): launch agents at normal priority unless the background is chosen\n\n"Run agents in the background" was on by default.\n\nCloses #756'
notice='"Give my apps priority over agents", called "Run agents in the background" in 1.3.1, comes back off for anyone who had it on there. Turn it on again in Settings, Agents'

repository_with() {
  local repo
  repo="$(mktemp -d "$work/repository.XXXXXX")" && [ -d "$repo" ] || return 1
  git init -q -b main "$repo"
  git -C "$repo" commit -q --allow-empty -m "feat: the first release"
  git -C "$repo" tag v1.3.1
  git -C "$repo" commit -q --allow-empty -m "$1"
  print -r -- "$repo"
}

notes() {
  git-cliff --offline --config "$1" --repository "$2" --use-branch-tags --unreleased --strip all 2>/dev/null
}

verdict() {
  local config="$1" repo listed

  repo="$(repository_with "$priority_commit")" || return 1
  listed="$(notes "$config" "$repo")"
  grep -qF -- "Launch agents at normal priority unless the background is chosen. ${notice} (" <<< "$listed" \
    || { echo "the 1.3.2 notes do not tell the owner the priority setting came back off"; return 1; }
  ! grep -q 'Closes #756' <<< "$listed" \
    || { echo "the notice pulled the commit body into the notes"; return 1; }
}

verdict "$real_config" || { echo "upgrade-notice: failed" >&2; exit 1; }

grep -v 'launch agents at normal priority' "$real_config" > "$work/broken.toml"
if verdict "$work/broken.toml" > /dev/null; then
  echo "upgrade-notice: did not notice the notice removed" >&2
  exit 1
fi

echo "upgrade-notice: the 1.3.2 notes say the priority setting comes back off and where to turn it on."
