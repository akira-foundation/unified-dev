#!/bin/zsh

ud_test_id() {
  if [[ -n "${UD_TEST_ID:-}" ]]; then
    print -r -- "$UD_TEST_ID"
    return 0
  fi
  if ud_build_on_ci; then
    print -r -- "$$"
    return 0
  fi
  local hash
  hash="$(printf '%s' "$1" | shasum 2>/dev/null | cut -c1-12)" || hash=""
  if [[ ! "$hash" =~ '^[0-9a-f]{12}$' ]]; then
    print -ru2 -- "==> could not derive a test id from $1"
    return 1
  fi
  print -r -- "wt-$hash"
}

ud_test_keeps_scratch() {
  [[ -n "${UD_TEST_ID:-}" ]] || ! ud_build_on_ci
}

ud_test_take_checkout() {
  ud_lock_wait "$1" "another run of this suite in this checkout" || return 1
  mkdir -p "$2"
  touch "$2"
}
