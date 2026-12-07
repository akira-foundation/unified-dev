#!/bin/zsh
# Sourced by the scripts that compile Swift, never run on its own. It keeps their compiles from
# taking the machine away from the person sitting at it.
#
#   source "${0:A:h}/build-queue.sh"
#   ud_build_background            this process and every child at background priority, when asked
#   UD_JOBS=($(ud_build_jobs))      the --jobs words for swift build and swift test
#   ud_queue_take                  wait for one of the machine's compile slots
#   ud_queue_release               give it back, from the caller's EXIT trap
#
# Environment:
#   UD_BUILD_JOBS        how many jobs one compile may run at once (default 4, 0 for no limit)
#   UD_BUILD_SLOTS       how many compiles may run at once across every worktree (default 2)
#   UD_BUILD_BACKGROUND  =1 runs at background priority (taskpolicy -b); off by default, because
#                        it throttles disk I/O as well and made a cold test-core run eight times slower
#   UD_BUILD_QUEUE       =0 skips the queue, =1 forces it
#   UD_BUILD_QUEUE_DIR   where the slots live (default .claude/build-queue in the main checkout)
#   UD_BUILD_QUEUE_POLL  seconds between two looks at a full queue (default 5)
#
# On a CI runner (CI or GITHUB_ACTIONS set) the queue and the default job limit are off: the runner belongs to one job, and every core it has is the job's to use.

ud_build_on_ci() {
  [[ -n "${CI:-}" || -n "${GITHUB_ACTIONS:-}" ]]
}

ud_build_wanted() {
  case "${(P)1:-}" in
    0) return 1 ;;
    1) return 0 ;;
    *) ! ud_build_on_ci ;;
  esac
}

ud_build_background() {
  [[ "${UD_BUILD_BACKGROUND:-}" == 1 ]] || return 0
  command -v taskpolicy >/dev/null 2>&1 || return 0
  taskpolicy -b -p $$ 2>/dev/null || true
}

ud_build_jobs() {
  local jobs="${UD_BUILD_JOBS:-}"
  if [[ -z "$jobs" ]]; then
    ud_build_on_ci && return 0
    jobs=4
  fi
  if [[ "$jobs" != <-> ]]; then
    print -ru2 -- "==> UD_BUILD_JOBS must be a whole number, not '$jobs'"
    return 1
  fi
  (( jobs > 0 )) && print -r -- "--jobs $jobs"
  return 0
}

ud_process_started() {
  LC_ALL=C TZ=UTC0 ps -o lstart= -p "$1" 2>/dev/null | tr -s ' ' | sed 's/^ //; s/ $//'
}

ud_lock_alive() {
  local holder="$1" pid started now
  pid="$(print -r -- "$holder" | sed -n 's/^pid=\([0-9][0-9]*\).*/\1/p')"
  kill -0 "$pid" 2>/dev/null || return 1
  started="$(print -r -- "$holder" | sed -n 's/.* started_at=\([^|]*\)|.*/\1/p')"
  [[ -z "$started" ]] && return 0
  now="$(ud_process_started "$pid")"
  [[ -z "$now" || "$now" == "$started" ]]
}

ud_lock_try() {
  local file="$1" stamp holder
  stamp="pid=$$ started_at=$(ud_process_started $$)| slug=${PWD:t} branch=$(git branch --show-current 2>/dev/null || true) since=$(date +%H:%M:%S)"
  if ! mkdir -p "${file:h}" 2>/dev/null || [[ ! -w "${file:h}" ]]; then
    print -ru2 -- "==> cannot write the lock directory ${file:h}"
    return 2
  fi
  ( setopt noclobber; print -r -- "$stamp" >"$file" ) 2>/dev/null && return 0
  holder="$(cat "$file" 2>/dev/null || true)"
  [[ -z "$holder" ]] && return 1
  if [[ "$holder" != pid=<->* ]]; then
    print -ru2 -- "==> $file is held by a reservation written by hand:"
    print -ru2 -- "    $holder"
    print -ru2 -- "    Remove it once that work is done, then run this again."
    return 2
  fi
  ud_lock_alive "$holder" && return 1
  if mv "$file" "$file.$$" 2>/dev/null; then
    if [[ "$(cat "$file.$$" 2>/dev/null)" == "$holder" ]]; then
      rm -f "$file.$$"
    else
      mv -n "$file.$$" "$file" 2>/dev/null
      rm -f "$file.$$"
    fi
  fi
  ( setopt noclobber; print -r -- "$stamp" >"$file" ) 2>/dev/null
}

ud_lock_wait() {
  local file="$1" what="$2" result announced=0
  while true; do
    ud_lock_try "$file" && return 0 || result=$?
    (( result == 2 )) && return 2
    if (( ! announced )); then
      print -r -- "==> waiting for $what: $(cat "$file" 2>/dev/null || true)"
      announced=1
    fi
    sleep "${UD_BUILD_QUEUE_POLL:-5}"
  done
}

ud_lock_release() {
  [[ "$(cat "$1" 2>/dev/null)" == "pid=$$ "* ]] && rm -f "$1"
  return 0
}

ud_queue_dir() {
  if [[ -n "${UD_BUILD_QUEUE_DIR:-}" ]]; then
    print -r -- "$UD_BUILD_QUEUE_DIR"
    return 0
  fi
  local common
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  print -r -- "${common:h}/.claude/build-queue"
}

UD_QUEUE_SLOT=""

ud_queue_take() {
  ud_build_wanted UD_BUILD_QUEUE || return 0
  if [[ -n "${UD_BUILD_QUEUE_HELD:-}" ]] && kill -0 "$UD_BUILD_QUEUE_HELD" 2>/dev/null; then
    return 0
  fi
  local slots="${UD_BUILD_SLOTS:-2}" dir slot n result announced=0
  if [[ "$slots" != <-> ]] || (( slots < 1 )); then
    print -ru2 -- "==> UD_BUILD_SLOTS must be a whole number above zero, not '$slots'"
    return 1
  fi
  dir="$(ud_queue_dir)" || return 0
  while true; do
    for n in {1..$slots}; do
      slot="$dir/slot.$n"
      ud_lock_try "$slot" && result=0 || result=$?
      if (( result == 0 )); then
        UD_QUEUE_SLOT="$slot"
        export UD_BUILD_QUEUE_HELD=$$
        return 0
      fi
      (( result == 2 )) && return 1
    done
    if (( ! announced )); then
      print -r -- "==> waiting for a compile slot, $slots of $slots are taken:"
      for n in {1..$slots}; do
        print -r -- "    $(cat "$dir/slot.$n" 2>/dev/null || print -r -- "slot $n, freed just now")"
      done
      announced=1
    fi
    sleep "${UD_BUILD_QUEUE_POLL:-5}"
  done
}

ud_queue_release() {
  [[ -n "$UD_QUEUE_SLOT" ]] || return 0
  ud_lock_release "$UD_QUEUE_SLOT"
  UD_QUEUE_SLOT=""
  [[ "${UD_BUILD_QUEUE_HELD:-}" == "$$" ]] && unset UD_BUILD_QUEUE_HELD
  return 0
}
