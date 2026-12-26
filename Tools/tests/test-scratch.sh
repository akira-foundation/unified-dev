#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
unset UD_TEST_ID UD_BUILD_JOBS UD_BUILD_SLOTS UD_BUILD_QUEUE UD_BUILD_QUEUE_HELD UD_BUILD_BACKGROUND

work="$(mktemp -d)"
holder=""
cleanup() {
  touch "$work/go.lock" 2>/dev/null || true
  [[ -n "$holder" ]] && kill "$holder" 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

failures=0
fail() { print -r -- "FAIL $1"; failures=$((failures + 1)); }
pass() { print -r -- "ok   $1"; }

test_id() {
  local dir="$1"
  shift
  (cd "$dir" && env -u CI -u GITHUB_ACTIONS "$@" zsh -c "set -euo pipefail; source '$ROOT/Tools/build-queue.sh'; source '$ROOT/Tools/test-scratch.sh'; ud_test_id \"\$PWD\"")
}

mkdir -p "$work/checkout-a" "$work/checkout-b"
first="$(test_id "$work/checkout-a")"
second="$(test_id "$work/checkout-a")"
other="$(test_id "$work/checkout-b")"
[[ "$first" == wt-* && "$first" == "$second" ]] && pass "the id is the same for two runs in one checkout" \
  || fail "two runs in one checkout gave '$first' and '$second'"
[[ "$first" != "$other" ]] && pass "two checkouts get different ids" || fail "two checkouts share '$first'"
[[ "$(test_id "$work/checkout-a" UD_TEST_ID=named)" == named ]] && pass "UD_TEST_ID wins" || fail "UD_TEST_ID was ignored"
on_ci_first="$(test_id "$work/checkout-a" CI=true)"
on_ci_second="$(test_id "$work/checkout-a" CI=true)"
[[ "$on_ci_first" != wt-* && "$on_ci_first" != "$on_ci_second" ]] && pass "on CI every run gets its own id" \
  || fail "on CI the ids were '$on_ci_first' and '$on_ci_second'"
mkdir -p "$work/no-hash"
print -r -- '#!/bin/zsh
exit 127' >"$work/no-hash/shasum"
chmod +x "$work/no-hash/shasum"
if test_id "$work/checkout-a" PATH="$work/no-hash:$PATH" >/dev/null 2>"$work/no-hash.err"; then
  fail "a checkout with no hash still got an id"
else
  grep -q "could not derive a test id" "$work/no-hash.err" && pass "no hash stops with a message rather than sharing one id" \
    || fail "no message when the hash is missing"
fi

fake="$work/bin"
mkdir -p "$fake"
cat > "$fake/swift" <<'SWIFT'
#!/bin/zsh
for arg in "$@"; do
  if [[ "$arg" == --show-bin-path ]]; then print -r -- "$FAKE_SWIFT_BIN"; exit 0; fi
done
[[ -n "${FAKE_SWIFT_WIDTH:-}" && "$1" == test ]] && print -r -- "${SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:-unlimited}" >"$FAKE_SWIFT_WIDTH"
print -r -- "$*" | sed -n 's/.*--scratch-path \([^ ]*\).*/\1/p' >>"$FAKE_SWIFT_LOG"
SWIFT
chmod +x "$fake/swift"

run_script() {
  local script="$1" log="$2"
  shift 2
  env -u CI -u GITHUB_ACTIONS PATH="$fake:$PATH" TMPDIR="$work/tmp" FAKE_SWIFT_LOG="$log" \
    FAKE_SWIFT_BIN="$work" UD_BUILD_QUEUE_DIR="$work/queue" "$@" zsh "$ROOT/Tools/$script"
}

mkdir -p "$work/tmp"
for script in test-core.sh test-browser-scripts.sh; do
  log="$work/$script.log"
  : >"$log"
  run_script "$script" "$log" >"$work/$script.out" 2>&1 || fail "$script failed: $(tail -5 "$work/$script.out")"
  run_script "$script" "$log" >>"$work/$script.out" 2>&1 || fail "$script failed again: $(tail -5 "$work/$script.out")"
  paths=("${(@f)$(sort -u "$log")}")
  if (( ${#paths} == 1 )) && [[ "${paths[1]}" == "$work/tmp/"*-build-wt-* ]]; then
    pass "$script builds into one directory named after the checkout, run after run"
  else
    fail "$script used: ${paths[*]}"
  fi
  [[ -d "${paths[1]}" ]] && pass "$script keeps its build directory for the next run" || fail "$script removed ${paths[1]}"
  touch -t 202001010000 "${paths[1]}"
  run_script "$script" "$log" >>"$work/$script.out" 2>&1 || fail "$script failed a third time"
  [[ -n "$(find "${paths[1]}" -maxdepth 0 -mtime -1)" ]] && pass "$script touches its build directory so the day-old sweep spares it" \
    || fail "$script left its build directory looking a day old"
done

log="$work/ci.log"
: >"$log"
run_script test-core.sh "$log" CI=true >"$work/ci.out" 2>&1 || fail "test-core.sh on CI failed: $(tail -5 "$work/ci.out")"
run_script test-core.sh "$log" CI=true >>"$work/ci.out" 2>&1 || fail "test-core.sh on CI failed again"
ci_paths=("${(@f)$(sort -u "$log")}")
(( ${#ci_paths} == 2 )) && pass "on CI each run builds into its own directory" || fail "on CI the runs used: ${ci_paths[*]}"
for p in "${ci_paths[@]}"; do
  [[ -e "$p" ]] && fail "on CI $p was left behind"
done
[[ -e "${ci_paths[1]}" || -e "${ci_paths[2]}" ]] || pass "on CI the build directory goes when the run ends"
log="$work/ci-named.log"
: >"$log"
run_script test-core.sh "$log" CI=true UD_TEST_ID=coverage >"$work/ci-named.out" 2>&1 || fail "a named run on CI failed"
[[ "$(cat "$log" | sort -u)" == "$work/tmp/unifieddev-core-build-coverage" && -d "$work/tmp/unifieddev-core-build-coverage" ]] \
  && pass "on CI a run named by UD_TEST_ID keeps its build directory" || fail "on CI the named run used or removed: $(cat "$log")"

width_of() {
  rm -f "$work/width"
  run_script test-core.sh "$work/width.log" FAKE_SWIFT_WIDTH="$work/width" "$@" >"$work/width.out" 2>&1 || true
  cat "$work/width" 2>/dev/null || print -r -- "no run"
}
unset UD_TEST_WIDTH SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH
for setting expected in "" 8 UD_TEST_WIDTH=3 3 UD_TEST_WIDTH=0 unlimited UD_TEST_WIDTH=many "no run"; do
  got="$(width_of ${setting:+"$setting"})"
  [[ "$got" == "$expected" ]] && pass "${setting:-no setting} runs test cases with a width of $expected" \
    || fail "${setting:-no setting} gave a width of '$got', not '$expected': $(tail -3 "$work/width.out")"
done

id="$(test_id "$ROOT")"
for script kind in test-core.sh core test-browser-scripts.sh browser; do
  lock="$work/tmp/unifieddev-$kind-run-$id.lock"
  rm -f "$work/in.lock" "$work/go.lock"
  env -u CI -u GITHUB_ACTIONS zsh -c "source '$ROOT/Tools/build-queue.sh'; ud_lock_try '$lock'; touch '$work/in.lock'; while [[ ! -e '$work/go.lock' ]]; do sleep 0.1; done; ud_lock_release '$lock'" &
  holder=$!
  tries=0
  until [[ -e "$work/in.lock" ]]; do (( ++tries > 100 )) && break; sleep 0.1; done
  log="$work/locked-$kind.log"
  : >"$log"
  run_script "$script" "$log" UD_BUILD_QUEUE_POLL=0.1 >"$work/locked-$kind.out" 2>&1 &
  waiter=$!
  tries=0
  until grep -q "another run of this suite in this checkout" "$work/locked-$kind.out" 2>/dev/null; do
    (( ++tries > 300 )) && break
    sleep 0.1
  done
  if [[ ! -s "$log" ]] && grep -q "another run of this suite in this checkout" "$work/locked-$kind.out"; then
    pass "$script: a second run in the same checkout waits for the first"
  else
    fail "$script: a second run did not wait: $(cat "$work/locked-$kind.out")"
  fi
  touch "$work/go.lock"
  wait "$holder" 2>/dev/null || true
  holder=""
  if wait "$waiter" && [[ -s "$log" ]]; then
    pass "$script: the second run goes ahead once the first is done"
  else
    fail "$script: the second run never went ahead: $(tail -5 "$work/locked-$kind.out")"
  fi
  [[ -e "$lock" ]] && fail "$script left its lock behind" || pass "$script gives its lock back"
done

(( failures == 0 )) || { print -r -- "$failures failed"; exit 1; }
