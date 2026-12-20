#!/bin/zsh
# Sourced by Tools/dev-build.sh and Tools/preview-clean.sh after Tools/build-queue.sh.
#
#   ud_fast_paths          names this worktree's cache, its repository's bench and their locks
#   ud_fast_bench_take     puts this worktree's cache on the bench, or a clone of the newest one
#   ud_fast_bench_park     moves the bench back to this worktree's cache
#   ud_fast_clean          removes this worktree's cache, refusing while its build runs
#
# Environment:
#   UD_FAST_CACHE_DIR    where every repository's caches live (default /tmp/unifieddev-dev-fast)
#   UD_FAST_SEED         =0 never seeds a new cache from another worktree's

ud_fast_key() {
  printf '%s' "$1" | shasum | cut -c1-12
}

ud_fast_paths() {
  local common
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || {
    print -ru2 -- "==> $PWD is not in a git repository, so it has no fast build cache"
    return 1
  }
  UD_FAST_REPO="${common:A}"
  UD_FAST_ROOT="${UD_FAST_CACHE_DIR:-/tmp/unifieddev-dev-fast}/$(ud_fast_key "$UD_FAST_REPO")"
  UD_FAST_ID="$(ud_fast_key "$PWD")"
  UD_FAST_BENCH="$UD_FAST_ROOT/bench"
  UD_FAST_BENCH_LOCK="$UD_FAST_ROOT/bench.lock"
  UD_FAST_CACHE="$UD_FAST_ROOT/caches/$UD_FAST_ID"
  UD_FAST_LOCK="$UD_FAST_CACHE.lock"
  UD_FAST_LOG="$UD_FAST_CACHE.log"
  UD_FAST_LEGACY="/tmp/unifieddev-dev-fast-$UD_FAST_ID"
  mkdir -p "$UD_FAST_ROOT/caches"
  [[ -f "$UD_FAST_ROOT/repository" ]] || print -r -- "$UD_FAST_REPO" >"$UD_FAST_ROOT/repository"
  [[ "$(cat "$UD_FAST_ROOT/repository")" == "$UD_FAST_REPO" ]] && return 0
  print -ru2 -- "==> $UD_FAST_ROOT belongs to $(cat "$UD_FAST_ROOT/repository"), not to $UD_FAST_REPO"
  return 1
}

ud_fast_seed() {
  [[ "${UD_FAST_SEED:-1}" == 0 ]] && return 0
  local stamp cache
  for stamp in "$UD_FAST_ROOT"/caches/*/built(N.om); do
    cache="${stamp:h}"
    [[ "$cache" == "$UD_FAST_CACHE" ]] && continue
    [[ "${cache:t}" =~ '^[0-9a-f]{12}$' ]] || continue
    [[ -d "$cache/src" && -d "$cache/build" ]] || continue
    print -r -- "$cache"
    return 0
  done
}

ud_fast_recover() {
  [[ -d "$UD_FAST_BENCH" ]] || return 0
  local owner
  owner="$(cat "$UD_FAST_BENCH/owner" 2>/dev/null || true)"
  if [[ "$owner" =~ '^[0-9a-f]{12}$' && ! -e "$UD_FAST_ROOT/caches/$owner" ]]; then
    print -r -- "==> returning the cache a stopped build left on the bench to its worktree"
    mv "$UD_FAST_BENCH" "$UD_FAST_ROOT/caches/$owner"
  else
    rm -rf "$UD_FAST_BENCH"
  fi
}

ud_fast_bench_fill() {
  local seed clone="$UD_FAST_ROOT/bench.seeding"
  if [[ -d "$UD_FAST_CACHE" ]]; then
    mv "$UD_FAST_CACHE" "$UD_FAST_BENCH"
    print -r -- "==> build cache: this worktree's own"
    return 0
  fi
  seed="$(ud_fast_seed)"
  if [[ -z "$seed" ]]; then
    mkdir -p "$UD_FAST_BENCH"
    print -r -- "==> build cache: cold"
    return 0
  fi
  rm -rf "$clone"
  if cp -cRp "$seed" "$clone" 2>/dev/null; then
    rm -f "$clone/built"
    mv "$clone" "$UD_FAST_BENCH"
    print -r -- "==> build cache: seeded from $(cat "$UD_FAST_BENCH/worktree" 2>/dev/null || print -r -- "${seed:t}")"
    return 0
  fi
  rm -rf "$clone"
  mkdir -p "$UD_FAST_BENCH"
  print -r -- "==> build cache: cold, the seed ${seed:t} could not be cloned"
}

ud_fast_bench_take() {
  ud_fast_recover
  ud_fast_bench_fill
  mkdir -p "$UD_FAST_BENCH/src" "$UD_FAST_BENCH/build"
  print -r -- "$UD_FAST_ID" >"$UD_FAST_BENCH/owner"
  print -r -- "$PWD" >"$UD_FAST_BENCH/worktree"
}

ud_fast_bench_park() {
  [[ -d "$UD_FAST_BENCH" && "$(cat "$UD_FAST_BENCH/owner" 2>/dev/null)" == "$UD_FAST_ID" ]] || return 0
  rm -rf "$UD_FAST_CACHE"
  mv "$UD_FAST_BENCH" "$UD_FAST_CACHE"
}

ud_fast_holder_alive() {
  local holder
  holder="$(cat "$1" 2>/dev/null || true)"
  [[ -n "$holder" ]] && ud_lock_alive "$holder"
}

ud_fast_clean() {
  local lock trash
  for lock in "$UD_FAST_LOCK" "$UD_FAST_LEGACY/lock.pid"; do
    if ud_fast_holder_alive "$lock"; then
      print -ru2 -- "==> a fast build of this worktree is running, so its cache was left alone: $(cat "$lock")"
      return 1
    fi
  done
  if [[ -d "$UD_FAST_CACHE" ]]; then
    trash="$UD_FAST_CACHE.removing.$$"
    mv "$UD_FAST_CACHE" "$trash"
    echo "==> removing $UD_FAST_CACHE"
    rm -rf "$trash"
  fi
  if [[ "$(cat "$UD_FAST_BENCH/owner" 2>/dev/null)" == "$UD_FAST_ID" ]] && ud_lock_try "$UD_FAST_BENCH_LOCK"; then
    if [[ "$(cat "$UD_FAST_BENCH/owner" 2>/dev/null)" == "$UD_FAST_ID" ]]; then
      echo "==> removing this worktree's cache from $UD_FAST_BENCH"
      rm -rf "$UD_FAST_BENCH"
    fi
    ud_lock_release "$UD_FAST_BENCH_LOCK"
  fi
  rm -f "$UD_FAST_LOG" "$UD_FAST_LOCK"
  if [[ -d "$UD_FAST_LEGACY" ]]; then
    echo "==> removing $UD_FAST_LEGACY"
    rm -rf "$UD_FAST_LEGACY"
  fi
  return 0
}
