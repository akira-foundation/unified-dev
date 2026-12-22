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

expect_issues "a fence in a bullet item" "" $'- ```\n  fixes #8\n  ```\n\nCloses #20' "20"
expect_issues "a fence in a numbered item" "" $'1. ```sh\n   fixes #21\n   ```\n2) ~~~\n   fixes #22\n   ~~~\nfixes #23' "23"
expect_issues "indented code after a heading" "" $'## Testing\n    fixes #24\nCloses #25' "25"
expect_issues "indented code after a thematic break" "" $'text\n\n---\n    fixes #26\n* * *\n    fixes #27' ""
expect_issues "indented code after a fence" "" $'Text\n```\nx\n```\n    fixes #28' ""
expect_issues "an indented line inside a list item" "" $'- item\n    closes #29' "29"
expect_issues "an http issue URL" "" "Fixes http://github.com/akira-foundation/unified-dev/issues/43" "43"
expect_issues "a longer fence holding a shorter one" "" $'````\n```\nfixes #9\n```\n````\nfixes #10' "10"
expect_issues "a fence line with an info string does not close a fence" "" $'```\n```js\n```\nfixes #3' "3"
expect_issues "a fence inside a blockquote" "" $'> ~~~\n> fixes #8\n> ~~~\n> closes #11' "11"
expect_issues "an indented code block" "" $'Example:\n\n    fixes #7\n\tcloses #12\n\nCloses #13' "13"
expect_issues "an indented line inside a paragraph" "" $'Text\n    closes #14' "14"
expect_issues "a code span across a line break" "" $'Run `foo\nfixes #6` then fixes #15' "15"
expect_issues "a double backtick span holding a backtick" "" 'See ``fixes #5 ` x`` and fixes #16' "16"
expect_issues "an unmatched backtick" "" 'A stray ` and fixes #17' "17"
expect_issues "a comment marker inside code" "" $'use `<!--` markers\n\nFixes #4' "4"
expect_issues "a comment marker inside a fence" "" $'```\n<!--\n```\nFixes #18' "18"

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
  "comment 12 main" "comment 12 release/" "comment 12 release/next" "comment 12 release/1" "comment 12 release/1.3" "comment 12 release/2.0.0.1" "comment 12 release/v1.3.3" "comment 12 release/1.3.3/x" "comment 12 release/1.3.3-" "comment 12 release/1.3.3-." "comment 12 xrelease/1.3.3" "comment 12 milestone/" "sideways a b"; do
  code=0
  zsh "$tool" ${(z)arguments} >/dev/null 2>&1 || code=$?
  (( code == 2 )) || no "'$arguments' exited $code rather than 2"
done

expect_comment() {
  local label=$1 expected=$2 got
  shift 2
  got="$(zsh "$tool" comment "$@")"
  [[ "$got" == "$expected" ]] || no "$label: expected '$expected', got '$got'"
}

expect_comment "a release branch" "Fixed by #776 in release/1.3.3; ships in v1.3.3." 776 release/1.3.3
expect_comment "an upper case prerelease" "Fixed by #9 in release/1.3.3-RC.1; ships in v1.3.3-RC.1." 9 release/1.3.3-RC.1
expect_comment "a hyphenated prerelease" "Fixed by #9 in release/1.4.0-beta-2; ships in v1.4.0-beta-2." 9 release/1.4.0-beta-2
expect_comment "a nested milestone" "Fixed by #9 in milestone/a/b; ships when that milestone is released." 9 milestone/a/b
expect_comment "a prerelease branch" "Fixed by #9 in release/1.4.0-rc.1; ships in v1.4.0-rc.1." 9 release/1.4.0-rc.1
expect_comment "a milestone branch" "Fixed by #12 in milestone/profiles; ships when that milestone is released." 12 milestone/profiles

permissions="$(awk '/^permissions:/ { on = 1; next } on && /^[^ ]/ { exit } on && NF' "$workflow" | sed 's/^ *//' | sort | paste -sd ' ' -)"
[[ "$permissions" == "issues: write pull-requests: read" ]] \
  || no "the workflow asks for '$permissions' rather than issues: write and pull-requests: read"
(( $(grep -c 'permissions:' "$workflow") == 1 )) || no "a job widens the workflow's permissions"
grep -q "types: \[closed\]" "$workflow" || no "the workflow does not run on a closed pull request"
grep -q "branches: \['release/\*\*', 'milestone/\*\*'\]" "$workflow" || no "the workflow is not limited to release and milestone bases"

condition="$(awk '/^    if: >-/ { on = 1; next } on && /^    [a-z]/ { exit } on' "$workflow" | sed 's/^ *//' | paste -sd ' ' -)"
[[ "$condition" == "github.event.pull_request.merged == true && github.event.pull_request.head.repo.full_name == github.repository && (startsWith(github.event.pull_request.base.ref, 'release/') || startsWith(github.event.pull_request.base.ref, 'milestone/'))" ]] \
  || no "the job condition is not merged, same repository and a release or milestone base: '$condition'"

step="$work/step.sh"
awk '/^        run: \|/ { on = 1; next } on && /^ {0,9}[^ ]/ { exit } on { sub(/^          /, ""); print }' "$workflow" > "$step"
[[ -s "$step" ]] || no "the step's script could not be read out of the workflow"
! grep -q '\${{' "$step" || no "the step interpolates an expression into its script rather than reading the environment"

fake="$work/bin"
mkdir -p "$fake"
cat > "$fake/gh" <<'FAKE'
#!/bin/sh
jq_filter=""
previous=""
for argument in "$@"; do
  [ "$previous" = "--jq" ] && jq_filter="$argument"
  previous="$argument"
done
case "$1 $2" in
  "pr view")
    [ "$3 $4 $5" = "$FAKE_NUMBER --repo $FAKE_REPO" ] || exit 4
    jq -r "$jq_filter" "$FAKE_DIR/pull.json"
    ;;
  "api repos/$FAKE_REPO/issues/"*)
    [ -f "$FAKE_DIR/issue-${2##*/}.json" ] || exit 1
    jq -r "$jq_filter" "$FAKE_DIR/issue-${2##*/}.json"
    ;;
  "issue close")
    grep -qx "$3" "$FAKE_DIR/locked" && exit 1
    printf '%s\n' "$*" >> "$FAKE_DIR/closed"
    ;;
  *) exit 3 ;;
esac
FAKE
chmod +x "$fake/gh"

run_step() {
  local refs=$1 text=$2 table=$3 locked=$4 ref row pull
  local -a entries fields
  rm -rf "$work/fake"
  mkdir -p "$work/fake" "$work/runner"
  for ref in ${(f)refs}; do
    entries+=("{\"number\": ${ref##*\#}, \"repository\": {\"name\": \"${${ref%%\#*}#*/}\", \"owner\": {\"login\": \"${ref%%/*}\"}}}")
  done
  print -r -- "{\"closingIssuesReferences\": [${(j:, :)entries}]}" > "$work/fake/pull.json"
  for row in ${(f)table}; do
    fields=(${=row})
    [[ "${fields[3]}" == true ]] && pull='{"url": "x"}' || pull=null
    print -r -- "{\"state\": \"${fields[2]}\", \"pull_request\": $pull}" > "$work/fake/issue-${fields[1]}.json"
  done
  print -r -- "$locked" > "$work/fake/locked"
  : > "$work/fake/closed"
  step_code=0
  step_output="$(cd "$root" && PATH="$fake:$PATH" FAKE_DIR="$work/fake" FAKE_REPO="$repository" FAKE_NUMBER=776 \
    RUNNER_TEMP="$work/runner" REPO="$repository" NUMBER=776 BASE="${step_base:-release/1.3.3}" BODY="$text" GH_TOKEN=unused \
    bash -e "$step" 2>&1)" || step_code=$?
  step_closed="$(<"$work/fake/closed")"
}

agreed="Fixed by #776 in release/1.3.3; ships in v1.3.3."
run_step "" $'Closes #1, fixes #2, fixes #3, fixes #4, fixes #5\nFixes someone/else#6' \
  $'1 open false\n2 closed false\n3 open true\n5 open false\n6 open false' ""
(( step_code == 0 )) || no "the step failed on issues it should only skip: $step_output"
[[ "$step_closed" == "issue close 1 --repo $repository --reason completed --comment $agreed"$'\n'"issue close 5 --repo $repository --reason completed --comment $agreed" ]] \
  || no "the step closed '$step_closed' rather than #1 and #5 as completed with the agreed comment"
[[ "$step_output" == *"#4 named by #776 could not be read"* ]] || no "an unreadable number is not reported"

run_step $'Akira-Foundation/Unified-Dev#7\nsomeone/else#9' "Closes #8" $'7 open false\n8 open false\n9 open false' ""
[[ "$step_closed" == "issue close 7 --repo $repository "* && "$step_closed" != *$'\n'* ]] \
  || no "the step did not take #7 alone from closingIssuesReferences over the body: '$step_closed' $step_output"

run_step "" "Closes #1 and closes #2" $'1 open false\n2 open false' "1"
(( step_code != 0 )) || no "a close that failed did not fail the step"
[[ "$step_closed" == "issue close 2 "* ]] || no "a close that failed stopped the issues after it: '$step_closed'"

run_step "" "Tidies the panel." "" ""
(( step_code == 0 )) && [[ -z "$step_closed" ]] || no "a pull request naming no issue closed something or failed"

step_base=release/next run_step "" "Tidies the panel." "" ""
(( step_code == 0 )) || no "a pull request naming no issue failed on a release branch not named for a version: $step_output"
step_base=release/next run_step "" "Closes #1" $'1 open false' ""
(( step_code != 0 )) && [[ -z "$step_closed" ]] || no "a release branch not named for a version closed '$step_closed' or did not fail"

(( failed == 0 )) || exit 1
print -- "closing-issues: ok"
