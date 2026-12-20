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
  (cd "$dir" && env -u CI -u GITHUB_ACTIONS "$@" zsh -c "source '$ROOT/Tools/build-queue.sh'; source '$ROOT/Tools/test-scratch.sh'; ud_test_id \"\$PWD\"")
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

fake="$work/bin"
mkdir -p "$fake"
cat > "$fake/swift" <<'SWIFT'
#!/bin/zsh
for arg in "$@"; do
  if [[ "$arg" == --show-bin-path ]]; then print -r -- "$FAKE_SWIFT_BIN"; exit 0; fi
done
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

id="$(test_id "$ROOT")"
lock="$work/tmp/unifieddev-core-run-$id.lock"
env -u CI -u GITHUB_ACTIONS zsh -c "source '$ROOT/Tools/build-queue.sh'; ud_lock_try '$lock'; touch '$work/in.lock'; while [[ ! -e '$work/go.lock' ]]; do sleep 0.1; done; ud_lock_release '$lock'" &
holder=$!
tries=0
until [[ -e "$work/in.lock" ]]; do (( ++tries > 100 )) && break; sleep 0.1; done
log="$work/locked.log"
: >"$log"
run_script test-core.sh "$log" UD_BUILD_QUEUE_POLL=0.1 >"$work/locked.out" 2>&1 &
waiter=$!
sleep 2
if [[ ! -s "$log" ]] && grep -q "another run of this suite in this checkout" "$work/locked.out"; then
  pass "a second run in the same checkout waits for the first"
else
  fail "a second run did not wait: $(cat "$work/locked.out")"
fi
touch "$work/go.lock"
if wait "$waiter" && [[ -s "$log" ]]; then
  pass "the second run goes ahead once the first is done"
else
  fail "the second run never went ahead: $(tail -5 "$work/locked.out")"
fi
[[ -e "$lock" ]] && fail "the run left its lock behind" || pass "the run gives its lock back"

(( failures == 0 )) || { print -r -- "$failures failed"; exit 1; }
