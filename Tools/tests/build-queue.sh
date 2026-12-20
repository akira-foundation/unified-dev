#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"
LIB="$ROOT/Tools/build-queue.sh"
unset UD_BUILD_JOBS UD_BUILD_SLOTS UD_BUILD_QUEUE UD_BUILD_QUEUE_HELD UD_BUILD_BACKGROUND

work="$(mktemp -d)"
holders=()
cleanup() {
  touch "$work"/go.{1..9} 2>/dev/null || true
  for pid in "${holders[@]}"; do kill "$pid" 2>/dev/null || true; done
  wait 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

failures=0
fail() { print -r -- "FAIL $1"; failures=$((failures + 1)); }
pass() { print -r -- "ok   $1"; }

wait_for() {
  local tries=0
  until eval "$1"; do
    (( ++tries > 100 )) && return 1
    sleep 0.1
  done
}

count() { ls "$1" 2>/dev/null | grep -cE "$2" || true; }

run_lib() {
  timeout 10 env -u CI -u GITHUB_ACTIONS UD_BUILD_QUEUE_POLL=0.1 UD_BUILD_QUEUE_DIR="$1" zsh -c "source '$LIB'; $2"
}

jobs_case() {
  local expected="$1" answer
  shift
  answer="$(env -u CI -u GITHUB_ACTIONS -u UD_BUILD_JOBS "$@" zsh -c "source '$LIB'; ud_build_jobs" 2>/dev/null)" || answer="error"
  [[ "$answer" == "$expected" ]] && pass "jobs: $* gives '$expected'" || fail "jobs: $* gave '$answer', wanted '$expected'"
}

jobs_case ""
jobs_case "--jobs 7" UD_BUILD_JOBS=7
jobs_case "" UD_BUILD_JOBS=0
jobs_case "" CI=true
jobs_case "--jobs 3" CI=true UD_BUILD_JOBS=3
jobs_case "error" UD_BUILD_JOBS=many

queue="$work/admits"
cat > "$work/holder.sh" <<EOF
#!/bin/zsh
set -euo pipefail
source '$LIB'
trap ud_queue_release EXIT
ud_queue_take
touch "$work/in.\$1"
while [[ ! -e "$work/go.\$1" ]]; do sleep 0.1; done
EOF
for n in 1 2 3 4; do
  env -u CI -u GITHUB_ACTIONS UD_BUILD_QUEUE_POLL=0.1 UD_BUILD_QUEUE_DIR="$queue" \
    zsh "$work/holder.sh" "$n" >"$work/out.$n" 2>&1 &
  holders+=($!)
done
wait_for '[[ "$(count "$work" "^in\.")" -ge 3 ]]' || true
sleep 1
admitted="$(count "$work" '^in\.')"
[[ "$admitted" == 3 ]] && pass "queue admits 3 of 4 by default" || fail "queue admitted $admitted of 4, wanted 3"
waiting=""
for n in 1 2 3 4; do [[ -e "$work/in.$n" ]] || waiting="$n"; done
if [[ -n "$waiting" ]] && grep -q "waiting for a compile slot" "$work/out.$waiting"; then
  pass "the fourth says it is waiting"
else
  fail "the fourth did not say it was waiting: $(cat "$work/out.${waiting:-1}" 2>/dev/null)"
fi
for n in 1 2 3 4; do
  if [[ -e "$work/in.$n" ]]; then touch "$work/go.$n"; break; fi
done
if wait_for '[[ -n "$waiting" && -e "$work/in.$waiting" ]]'; then
  pass "a released slot lets the fourth in"
else
  fail "the fourth never got a slot"
fi
touch "$work"/go.{1..4}
for pid in "${holders[@]}"; do wait "$pid" 2>/dev/null || true; done
holders=()
[[ "$(count "$queue" '^slot\.')" == 0 ]] && pass "every slot is gone once its holder exits" || fail "slots left behind: $(ls "$queue")"

orphan="$work/orphan"
mkdir -p "$orphan"
zsh -c 'exit 0' &
dead=$!
wait "$dead" || true
print -r -- "pid=$dead started_at=Mon Jan  1 00:00:00 2024| slug=gone branch=gone since=00:00:00" >"$orphan/slot.1"
print -r -- "pid=$$ started_at=Mon Jan  1 00:00:00 2024| slug=reused branch=reused since=00:00:00" >"$orphan/slot.2"
if answer="$(timeout 10 env -u CI -u GITHUB_ACTIONS UD_BUILD_SLOTS=1 UD_BUILD_QUEUE_POLL=0.1 UD_BUILD_QUEUE_DIR="$orphan" \
  zsh -c "source '$LIB'; ud_queue_take; cat '$orphan/slot.1'; print -r -- me=\$\$")"; then
  me="$(print -r -- "$answer" | sed -n 's/^me=//p')"
  [[ "$answer" == "pid=$me "* ]] && pass "a slot whose pid is dead is taken over" || fail "orphan not taken over: $answer"
else
  fail "a slot whose pid is dead blocked the queue"
fi
rm -f "$orphan/slot.1"
if answer="$(timeout 10 env -u CI -u GITHUB_ACTIONS UD_BUILD_SLOTS=1 UD_BUILD_QUEUE_POLL=0.1 UD_BUILD_QUEUE_DIR="$orphan" \
  zsh -c "mv '$orphan/slot.2' '$orphan/slot.1'; source '$LIB'; ud_queue_take; cat '$orphan/slot.1'; print -r -- me=\$\$")"; then
  me="$(print -r -- "$answer" | sed -n 's/^me=//p')"
  [[ "$answer" == "pid=$me "* ]] && pass "a slot whose pid was reused by another process is taken over" || fail "reused pid not taken over: $answer"
else
  fail "a slot whose pid was reused blocked the queue"
fi
print -r -- "kept for the owner" >"$orphan/slot.1"
if run_lib "$orphan" "UD_BUILD_SLOTS=1 ud_queue_take" >/dev/null 2>"$work/hand.err"; then
  fail "a reservation written by hand was taken over"
else
  grep -q "written by hand" "$work/hand.err" && pass "a reservation written by hand is left alone and reported" || fail "no report for a hand reservation"
fi
[[ "$(cat "$orphan/slot.1")" == "kept for the owner" ]] || fail "the hand reservation was changed"

locale_dir="$work/locale"
cat > "$work/locale-holder.sh" <<EOF
#!/bin/zsh
set -euo pipefail
source '$LIB'
trap ud_queue_release EXIT
ud_queue_take
touch "$work/in.locale"
while [[ ! -e "$work/go.locale" ]]; do sleep 0.1; done
EOF
env -u CI -u GITHUB_ACTIONS LC_ALL=pt_PT.UTF-8 TZ=Asia/Tokyo UD_BUILD_SLOTS=1 UD_BUILD_QUEUE_POLL=0.1 \
  UD_BUILD_QUEUE_DIR="$locale_dir" zsh "$work/locale-holder.sh" >/dev/null 2>&1 &
holders+=($!)
if wait_for '[[ -e "$work/in.locale" ]]'; then
  if timeout 3 env -u CI -u GITHUB_ACTIONS LC_ALL=C TZ=UTC UD_BUILD_SLOTS=1 UD_BUILD_QUEUE_POLL=0.1 \
    UD_BUILD_QUEUE_DIR="$locale_dir" zsh -c "source '$LIB'; ud_queue_take" >/dev/null 2>&1; then
    fail "a live holder under another locale and time zone was taken over"
  else
    pass "a live holder under another locale and time zone keeps its slot"
  fi
else
  fail "the locale holder never got a slot"
fi
touch "$work/go.locale"

if run_lib "/dev/null/queue" "ud_queue_take" >/dev/null 2>"$work/unwritable.err"; then
  fail "an unwritable queue directory was accepted"
else
  grep -q "cannot write" "$work/unwritable.err" && pass "an unwritable queue directory stops with a message" || fail "no message for an unwritable queue directory"
fi

full="$work/full"
mkdir -p "$full"
print -r -- "pid=$$ slug=test" >"$full/slot.1"
if timeout 10 env -u CI -u GITHUB_ACTIONS UD_BUILD_SLOTS=1 UD_BUILD_QUEUE_DIR="$full" UD_BUILD_QUEUE_HELD=$$ \
  zsh -c "source '$LIB'; ud_queue_take" >/dev/null 2>&1; then
  pass "a script started by a slot holder does not queue behind its own parent"
else
  fail "a nested script waited for its parent's slot"
fi
if timeout 10 env CI=true UD_BUILD_SLOTS=1 UD_BUILD_QUEUE_DIR="$full" zsh -c "source '$LIB'; ud_queue_take" >/dev/null 2>&1; then
  pass "on CI the queue is off"
else
  fail "on CI the queue waited"
fi

fake="$work/bin"
mkdir -p "$fake"
cat > "$fake/swift" <<'EOF'
#!/bin/zsh
for arg in "$@"; do
  if [[ "$arg" == --show-bin-path ]]; then print -r -- "$FAKE_SWIFT_BIN"; exit 0; fi
done
{
  print -r -- "args: $*"
  print -r -- "slots: $(cat "$UD_BUILD_QUEUE_DIR"/slot.* 2>/dev/null | cut -d' ' -f1 | tr '\n' ' ')"
  print -r -- "pri: $(ps -o pri= -p $$ | tr -d ' ')"
} >>"$FAKE_SWIFT_LOG"
EOF
chmod +x "$fake/swift"

script_case() {
  local script="$1" name="$2" expect_jobs="$3"
  shift 3
  local log="$work/$name.log" queue_dir="$work/$name.queue" tmp="$work/$name.tmp"
  mkdir -p "$tmp"
  : >"$log"
  if ! env -u CI -u GITHUB_ACTIONS -u UD_BUILD_JOBS -u UD_TEST_ID PATH="$fake:$PATH" TMPDIR="$tmp" \
    FAKE_SWIFT_LOG="$log" FAKE_SWIFT_BIN="$work" UD_BUILD_QUEUE_DIR="$queue_dir" "$@" \
    zsh "$ROOT/Tools/$script" >"$work/$name.out" 2>&1; then
    fail "$name: $script failed: $(tail -5 "$work/$name.out")"
    return
  fi
  local calls="$(grep -c '^args:' "$log" || true)" with_jobs="$(grep -c "^args:.*$expect_jobs" "$log" || true)"
  if [[ -n "$expect_jobs" ]]; then
    (( calls > 0 && calls == with_jobs )) && pass "$name: every swift call carries '$expect_jobs'" \
      || fail "$name: $with_jobs of $calls swift calls carry '$expect_jobs': $(cat "$log")"
  else
    grep -q -- '--jobs' "$log" && fail "$name: --jobs passed: $(cat "$log")" || pass "$name: no --jobs"
  fi
}

script_case test-core.sh core-jobs "--jobs 7" UD_BUILD_JOBS=7
script_case test-core.sh core-background "" UD_BUILD_BACKGROUND=1
grep -q '^slots: pid=' "$work/core-jobs.log" && pass "test-core.sh holds a slot while swift runs" || fail "test-core.sh ran swift without a slot: $(cat "$work/core-jobs.log")"
[[ "$(count "$work/core-jobs.queue" '^slot\.')" == 0 ]] && pass "test-core.sh gives its slot back" || fail "test-core.sh left its slot"
script_case test-core.sh core-ci "" CI=true
script_case test-browser-scripts.sh browser-jobs "--jobs 5" UD_BUILD_JOBS=5
grep -q '^slots: pid=' "$work/browser-jobs.log" && pass "test-browser-scripts.sh holds a slot while swift runs" || fail "test-browser-scripts.sh ran swift without a slot"

if command -v taskpolicy >/dev/null 2>&1; then
  grep -q '^pri: 4$' "$work/core-background.log" && pass "UD_BUILD_BACKGROUND=1 runs swift at background priority" \
    || fail "swift did not run at background priority: $(grep '^pri' "$work/core-background.log")"
  grep -q '^pri: 4$' "$work/core-jobs.log" && fail "background priority applied by default" || pass "no background priority by default"
else
  pass "background priority not checked: no taskpolicy on this machine"
fi

(( failures == 0 )) || { print -r -- "$failures failed"; exit 1; }
