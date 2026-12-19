#!/bin/zsh
set -euo pipefail

usage() {
  print -u2 -- "usage: ${0:t} classify <head-ref> <base> <head>"
  print -u2 -- "       ${0:t} verify <head-ref> <merged> <head>"
  exit 2
}

commit_of() {
  git rev-parse --verify --quiet "$1^{commit}" || { print -u2 -- "${0:t}: no commit named '$1'"; exit 2; }
}

carries_history() {
  local head_ref=$1 base=$2 head=$3 merge parent
  local -a fields

  case "$head_ref" in
    release/*|merge/*|milestone/*|main|master|develop)
      print -r -- "$head_ref is a line that carries history"
      return 0
      ;;
  esac

  for merge in $(git rev-list --merges "$base..$head"); do
    fields=(${(z)"$(git rev-list --parents -n 1 "$merge")"})
    for parent in "${(@)fields[3,-1]}"; do
      if ! git merge-base --is-ancestor "$parent" "$base"; then
        print -r -- "merge ${merge[1,8]} brings in ${parent[1,8]}, which the base did not hold"
        return 0
      fi
    done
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
