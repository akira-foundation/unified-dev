#!/bin/zsh
set -euo pipefail

program="${0:t}"
history_lines=(
  refs/heads/main refs/heads/master refs/heads/develop refs/heads/release refs/heads/milestone
  refs/remotes/origin/main refs/remotes/origin/master refs/remotes/origin/develop
  refs/remotes/origin/release refs/remotes/origin/milestone
)

usage() {
  print -u2 -- "usage: $program classify <head-ref> <base> <head>"
  print -u2 -- "       $program verify <head-ref> <merged> <head>"
  exit 2
}

commit_of() {
  git rev-parse --verify --quiet "$1^{commit}" || { print -u2 -- "$program: no commit named '$1'"; exit 2; }
}

line_holding() {
  local commit=$1 line
  for line in $(git for-each-ref --format='%(refname)' "${history_lines[@]}"); do
    if git merge-base --is-ancestor "$commit" "$line"; then
      print -r -- "${line#refs/(heads|remotes/origin)/}"
      return 0
    fi
  done
  return 1
}

carries_history() {
  local head_ref=$1 base=$2 head=$3 commit line

  case "$head_ref" in
    release/*|merge/*|milestone/*|main|master|develop)
      print -r -- "$head_ref is a line that carries history"
      return 0
      ;;
  esac

  for commit in $(git rev-list --topo-order "$base..$head"); do
    if line="$(line_holding "$commit")"; then
      print -r -- "it brings in ${commit[1,8]}, which $line already holds"
      return 0
    fi
  done

  return 1
}

classify() {
  (( $# == 3 )) || usage
  local base head reason
  base="$(commit_of "$2")"
  head="$(commit_of "$3")"
  if reason="$(carries_history "$1" "$base" "$head")"; then
    print -r -- "merge commit: $reason"
  else
    print -r -- "any method"
  fi
}

verify() {
  (( $# == 3 )) || usage
  local merged head reason
  local -a fields
  merged="$(commit_of "$2")"
  head="$(commit_of "$3")"
  fields=(${(z)"$(git rev-list --parents -n 1 "$merged")"})

  if (( ${#fields} != 2 )); then
    print -r -- "kept: ${merged[1,8]} is not a single-parent commit"
    return 0
  fi

  if reason="$(carries_history "$1" "${fields[2]}" "$head")"; then
    print -r -- "squashed: ${merged[1,8]} has one parent, and $reason"
    return 1
  fi

  print -r -- "kept: a squash of work that carries no history"
}

case "${1:-}" in
  classify) shift; classify "$@" ;;
  verify) shift; verify "$@" ;;
  *) usage ;;
esac
