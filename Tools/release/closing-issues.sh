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

without_code_spans() {
  setopt local_options extended_glob
  print -r -- "${1//\`[^\`]#\`/ }"
}

prose_of() {
  local text line fence=""
  local -a kept
  text="${(L)$(<"$1")}"
  text="${text//$'\r'/}"
  while [[ "$text" == *'<!--'* ]]; do
    if [[ "${text#*<!--}" == *'-->'* ]]; then
      text="${text%%<!--*}${${text#*<!--}#*-->}"
    else
      text="${text%%<!--*}"
    fi
  done
  for line in "${(@f)text}"; do
    if [[ -z "$fence" && "$line" =~ '^ {0,3}(```|~~~)' ]]; then
      fence="${match[1]}"
      continue
    fi
    if [[ -n "$fence" && "$line" =~ "^ {0,3}$fence" ]]; then
      fence=""
      continue
    fi
    [[ -n "$fence" ]] && continue
    kept+=("$(without_code_spans "$line")")
  done
  print -r -- "${(F)kept}"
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
  [[ "$2" == (release|milestone)/?* ]] || { print -u2 -- "$program: not a release or milestone branch: '$2'"; exit 2; }
  print -r -- "Fixed by #$1 in $2; ships in the next $2 release."
}

case "${1:-}" in
  issues) shift; issues "$@" ;;
  comment) shift; comment "$@" ;;
  *) usage ;;
esac
