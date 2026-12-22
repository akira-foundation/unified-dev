#!/bin/zsh
set -euo pipefail

root="${0:A:h}/../../.."
tool="$root/Tools/release/closing-issues.sh"
workflow="$root/.github/workflows/close-issues.yml"
repository=akira-foundation/unified-dev
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failed=0
no() { failed=1; print -u2 -- "closing-issues: $1"; }

references="$work/references.txt"
body="$work/body.md"

expect_issues() {
  local label=$1 refs=$2 text=$3 expected=$4 got
  print -rn -- "$refs" > "$references"
  print -rn -- "$text" > "$body"
  got="$(zsh "$tool" issues "$repository" "$references" "$body" | paste -sd ' ' -)"
  [[ "$got" == "$expected" ]] || no "$label: expected '$expected', got '$got'"
}

for word in close closes closed fix fixes fixed resolve resolves resolved; do
  expect_issues "'$word #12'" "" "$word #12" "12"
  expect_issues "'${(U)word}: #12'" "" "${(U)word}: #12" "12"
  expect_issues "'${(C)word}:#12'" "" "${(C)word}:#12" "12"
done

expect_issues "a body with no keyword" "" "Refactors the panel, see #12." ""
expect_issues "an empty body" "" "" ""
expect_issues "a reference with no keyword before it" "" "Related to #12" ""
expect_issues "a keyword inside another word" "" "prefixes #12 and unfixed #13" ""
expect_issues "a keyword on one line and the number on the next" "" $'Closes\n#12' ""
expect_issues "a number running into letters" "" "Closes #12abc" ""
expect_issues "issue zero" "" "Closes #0" ""
expect_issues "a leading zero" "" "Closes #012" "12"
expect_issues "a full stop after the number" "" "This closes #12." "12"
expect_issues "several, each with its keyword, out of order and repeated" "" \
  $'Fixes #30, closes #4\nResolves #30\r\nand fixed #7' "4 7 30"
expect_issues "a second number without its own keyword" "" "Closes #4, #5" "4"
expect_issues "this repository named in full" "" "Closes akira-foundation/unified-dev#40" "40"
expect_issues "this repository named in another case" "" "Closes Akira-Foundation/Unified-Dev#41" "41"
expect_issues "an issue URL of this repository" "" "Fixes https://github.com/akira-foundation/unified-dev/issues/42" "42"
expect_issues "another repository" "" "Closes akira-foundation/unified-dev-landing-page#9" ""
expect_issues "an issue URL of another repository" "" "Fixes https://github.com/someone/else/issues/9" ""
expect_issues "a pull request URL" "" "Fixes https://github.com/akira-foundation/unified-dev/pull/9" ""
expect_issues "inline code" "" 'Run `gh issue close` to see `closes #50`, then closes #51' "51"
expect_issues "a fenced block" "" $'```\nfixes #60\n```\n~~~sh\ncloses #61\n~~~\nFixes #62' "62"
expect_issues "a backtick fence inside a tilde fence" "" $'~~~\n```\ncloses #63\n~~~\ncloses #64' "64"
expect_issues "an HTML comment from the template" "" $'<!-- Closes #70 -->\nCloses #71\n<!--\nfixes #72\n-->' "71"
expect_issues "an unclosed HTML comment" "" $'Closes #73 <!-- fixes #74' "73"

expect_issues "references win over the body" $'akira-foundation/unified-dev#5\n' "Closes #6" "5"
expect_issues "references to another repository close nothing here" $'someone/else#5\n' "Closes #6" ""
expect_issues "references in another case" $'Akira-Foundation/Unified-Dev#8\nakira-foundation/unified-dev#3\n' "" "3 8"
expect_issues "blank references fall back to the body" $'\n  \n' "Closes #6" "6"

print -rn -- "" > "$body"
for refs in "#5" "unified-dev#5" "akira-foundation/unified-dev#x" "closes #5"; do
  print -r -- "$refs" > "$references"
  code=0
  zsh "$tool" issues "$repository" "$references" "$body" >/dev/null 2>&1 || code=$?
  (( code == 2 )) || no "the reference '$refs' exited $code rather than 2"
done

: > "$references"
for arguments in "" "issues" "issues $repository $references" "issues not-a-repository $references $body" \
  "issues $repository $work/missing $body" "issues $repository $references $work/missing" \
  "comment" "comment 12" "comment abc release/1.3.3" "comment 0 release/1.3.3" "comment 12 develop" \
  "comment 12 main" "comment 12 release/" "sideways a b"; do
  code=0
  zsh "$tool" ${(z)arguments} >/dev/null 2>&1 || code=$?
  (( code == 2 )) || no "'$arguments' exited $code rather than 2"
done

[[ "$(zsh "$tool" comment 776 release/1.3.3)" == "Fixed by #776 in release/1.3.3; ships in the next release/1.3.3 release." ]] \
  || no "the comment for a release branch is not the agreed text"
[[ "$(zsh "$tool" comment 12 milestone/profiles)" == "Fixed by #12 in milestone/profiles; ships in the next milestone/profiles release." ]] \
  || no "the comment for a milestone branch is not the agreed text"

permissions="$(awk '/^permissions:/ { on = 1; next } on && /^[^ ]/ { exit } on && NF' "$workflow" | sed 's/^ *//' | sort | paste -sd ' ' -)"
[[ "$permissions" == "issues: write pull-requests: read" ]] \
  || no "the workflow asks for '$permissions' rather than issues: write and pull-requests: read"
(( $(grep -c 'permissions:' "$workflow") == 1 )) || no "a job widens the workflow's permissions"
grep -q "types: \[closed\]" "$workflow" || no "the workflow does not run on a closed pull request"
grep -q "branches: \['release/\*\*', 'milestone/\*\*'\]" "$workflow" || no "the workflow is not limited to release and milestone bases"
grep -q "github.event.pull_request.merged == true" "$workflow" || no "the workflow does not wait for a merge"
grep -q "Tools/release/closing-issues.sh issues" "$workflow" || no "the workflow does not ask the script which issues to close"
grep -q -- "--reason completed" "$workflow" || no "the workflow does not close as completed"
grep -q '"$state" != "open"' "$workflow" || no "the workflow does not leave an issue that is not open"
! grep -q "gh issue reopen" "$workflow" || no "the workflow reopens an issue"

(( failed == 0 )) || exit 1
print -- "closing-issues: ok"
