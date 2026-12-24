#!/bin/zsh
set -euo pipefail

program="${0:t}"
name='[a-z0-9_.-]+'
reference="(https?://github\\.com/$name/$name/issues/[0-9]+|($name/$name)?#[0-9]+)"
keyword='(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved)'
closing="(^|[^a-z0-9_])$keyword(:[[:blank:]]*|[[:blank:]]+)$reference([^a-z0-9_/#]|\$)"

usage() {
  print -u2 -- "usage: $program issues <owner/name> <references-file> <body-file>"
  print -u2 -- "       $program comment <pull-request> <base-branch>"
  exit 2
}

readable() {
  [[ -f "$1" && -r "$1" ]] || { print -u2 -- "$program: cannot read '$1'"; exit 2; }
}

issue_of() {
  local ref=$1 repository=$2 owner number
  if [[ "$ref" == http* ]]; then
    owner="${${ref#*://github.com/}%/issues/*}"
    number="${ref##*/}"
  else
    owner="${ref%%\#*}"
    number="${ref##*\#}"
  fi
  [[ -n "$owner" && "$owner" != "$repository" ]] && return 0
  (( 10#$number > 0 )) && print -r -- $(( 10#$number ))
  return 0
}

without_blocks() {
  local line fence="" fence_end="" after_paragraph=0
  local list_marker='(([-+*]|[0-9]{1,9}[.)])[[:blank:]]+)*'
  local backtick_fence="^[[:blank:]]*${list_marker}(\`{3,})[^\`]*\$"
  local tilde_fence="^[[:blank:]]*${list_marker}(~{3,})"
  local heading='^ {0,3}(#{1,6}([[:blank:]]|$)|(-[[:blank:]]*){3,}$|(\*[[:blank:]]*){3,}$|(_[[:blank:]]*){3,}$|(=[[:blank:]]*)+$)'
  local -a kept
  for line in "${(@f)1}"; do
    [[ "$line" =~ '^( {0,3}> ?)+' ]] && line="${line[MEND+1,-1]}"
    if [[ -n "$fence" ]]; then
      [[ "$line" =~ $fence_end ]] && fence=""
      continue
    fi
    if [[ "$line" =~ $backtick_fence || "$line" =~ $tilde_fence ]]; then
      fence="${match[-1]}"
      fence_end="^[[:blank:]]*${fence[1]}{${#fence},}[[:blank:]]*\$"
      after_paragraph=0
      continue
    fi
    if [[ "$line" =~ $'^(    |\t)' ]] && (( ! after_paragraph )); then
      continue
    fi
    after_paragraph=1
    [[ -z "${line//[[:blank:]]/}" || "$line" =~ $heading ]] && after_paragraph=0
    kept+=("$line")
  done
  print -r -- "${(F)kept}"
}

without_code_spans() {
  local text=$1 out="" run rest closing_run
  while [[ "$text" =~ '`+' ]]; do
    out+="${text[1,MBEGIN-1]}"
    run=$MATCH
    rest="${text[MEND+1,-1]}"
    closing_run="(^|[^\`])${run}([^\`]|\$)"
    if [[ "$rest" =~ $closing_run ]]; then
      out+=" "
      text="${match[2]}${rest[MEND+1,-1]}"
      continue
    fi
    out+="$run"
    text="$rest"
  done
  print -r -- "$out$text"
}

without_comments() {
  local text=$1
  while [[ "$text" == *'<!--'* ]]; do
    if [[ "${text#*<!--}" == *'-->'* ]]; then
      text="${text%%<!--*}${${text#*<!--}#*-->}"
      continue
    fi
    text="${text%%<!--*}"
  done
  print -r -- "$text"
}

prose_of() {
  local text
  text="${(L)$(<"$1")}"
  text="${text//$'\r'/}"
  without_comments "$(without_code_spans "$(without_blocks "$text")")"
}

from_body() {
  local rest repository=$2
  rest="$(prose_of "$1")"
  while [[ "$rest" =~ $closing ]]; do
    issue_of "${match[4]}" "$repository"
    rest="${rest[MEND+1,-1]}"
  done
}

from_references() {
  local line repository=$2
  for line in "${(@f)${(L)$(<"$1")}}"; do
    [[ -z "${line//[[:space:]]/}" ]] && continue
    [[ "$line" =~ "^$name/$name#[0-9]+\$" ]] || { print -u2 -- "$program: not a reference: '$line'"; exit 2; }
    issue_of "$line" "$repository"
  done
}

issues() {
  (( $# == 3 )) || usage
  local repository="${(L)1}"
  local -a found
  [[ "$repository" =~ "^$name/$name\$" ]] || { print -u2 -- "$program: not a repository: '$1'"; exit 2; }
  readable "$2"
  readable "$3"
  if [[ -n "${$(<"$2")//[[:space:]]/}" ]]; then
    found=($(from_references "$2" "$repository"))
  else
    found=($(from_body "$3" "$repository"))
  fi
  (( ${#found} )) && print -rl -- ${(onu)found}
  return 0
}

comment() {
  (( $# == 2 )) || usage
  [[ "$1" =~ '^[1-9][0-9]*$' ]] || { print -u2 -- "$program: not a pull request: '$1'"; exit 2; }
  if [[ "$2" =~ '^release/([0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]*[0-9A-Za-z])?)$' ]]; then
    print -r -- "Fixed by #$1 in $2; ships in v${match[1]}."
    return 0
  fi
  [[ "$2" == milestone/?* ]] || { print -u2 -- "$program: not a release/X.Y.Z or milestone branch: '$2'"; exit 2; }
  print -r -- "Fixed by #$1 in $2; ships when that milestone is released."
}

case "${1:-}" in
  issues) shift; issues "$@" ;;
  comment) shift; comment "$@" ;;
  *) usage ;;
esac
