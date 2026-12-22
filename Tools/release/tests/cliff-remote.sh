#!/bin/zsh
set -euo pipefail

root="${0:A:h:h:h:h}"
failed=0
no() { failed=1; print -u2 -- "cliff-remote: $1"; }

swift_value() {
  sed -nE "s/^ *public static let $1 = \"([^\"]+)\"$/\\1/p" "$root/Sources/Core/Support/AppRepository.swift"
}

toml_value() {
  awk -v key="$1" '/^\[remote\.github\]/ { inside = 1; next } /^\[/ { inside = 0 } inside && $1 == key { gsub(/"/, "", $3); print $3 }' "$root/cliff.toml"
}

owner="$(swift_value owner)"
name="$(swift_value name)"
[ -n "$owner" ] && [ -n "$name" ] || no "could not read the owner and name from AppRepository.swift"

[ "$(toml_value owner)" = "$owner" ] || no "cliff.toml names the owner $(toml_value owner), the app names $owner"
[ "$(toml_value repo)" = "$name" ] || no "cliff.toml names the repository $(toml_value repo), the app names $name"

for doc in README.md CONTRIBUTING.md; do
  stale="$(grep -nE "github\.com/$owner/[A-Za-z0-9._-]+" "$root/$doc" | grep -vE "github\.com/$owner/$name([/.\"\) ]|$)" || true)"
  [ -z "$stale" ] || no "$doc links a repository other than $owner/$name: $stale"
done

if command -v git-cliff >/dev/null; then
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  export GIT_AUTHOR_NAME=release-test GIT_AUTHOR_EMAIL=release-test@example.invalid
  export GIT_COMMITTER_NAME=release-test GIT_COMMITTER_EMAIL=release-test@example.invalid
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY
  git init -q -b main "$work/repository"
  cd "$work/repository"
  git commit -q --allow-empty -m "fix(app): first"
  git tag v1.0.0
  git commit -q --allow-empty -m "fix(app): second"
  section="$(git-cliff --offline --config "$root/cliff.toml" --unreleased --tag v1.0.1 --strip all 2>/dev/null)"
  links="$(grep -oE 'https://github\.com/[^)]+' <<< "$section" || true)"
  [ -n "$links" ] || no "git-cliff wrote no links for a new section"
  while IFS= read -r link; do
    [ -z "$link" ] || [[ "$link" == "https://github.com/$owner/$name/"* ]] || no "git-cliff links $link, not $owner/$name"
  done <<< "$links"
fi

(( failed == 0 )) || exit 1
print -- "cliff-remote: cliff.toml, README.md and CONTRIBUTING.md all name $owner/$name."
