#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT="$PWD"

work="$(mktemp -d)"
work="${work:A}"
legacy=""
cleanup() {
  [[ -n "$legacy" ]] && rm -rf "$legacy"
  rm -rf "$work"
}
trap cleanup EXIT

failures=0
fail() { print -r -- "FAIL $1"; failures=$((failures + 1)); }
pass() { print -r -- "ok   $1"; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi }

fast="$work/fast"
bin="$work/bin"
mkdir -p "$bin"
cat > "$bin/swift" <<'EOF'
#!/bin/zsh
set -euo pipefail
for arg in "$@"; do
  [[ "$arg" == --show-bin-path ]] && { print -r -- "$PWD/.build/debug"; exit 0; }
done
busy="$(pwd -P)/../busy"
mkdir "$busy" 2>/dev/null || print -r -- "overlap $(pwd -P)" >>"$FAKE_SWIFT_LOG"
sleep "${FAKE_SWIFT_SLEEP:-0}"
objects=.build/debug/objects
mkdir -p "$objects"
compiled=()
for source in Sources/*.swift(N); do
  object="$objects/${source:t:r}.o"
  if [[ ! -e "$object" || "$source" -nt "$object" ]]; then
    cp "$source" "$object"
    compiled+=("${source:t}")
  fi
done
for object in "$objects"/*.o(N); do
  [[ -e "Sources/${object:t:r}.swift" ]] || rm -f "$object"
done
app=.build/debug/UnifiedDev.app/Contents
mkdir -p "$app/MacOS"
cat /dev/null "$objects"/*.o(N) >"$app/MacOS/UnifiedDev"
cp Resources/Info.plist "$app/Info.plist"
print -r -- "repo=$FAKE_REPO cwd=$(pwd -P) compiled=${compiled[*]}" >>"$FAKE_SWIFT_LOG"
rmdir "$busy"
EOF
cat > "$bin/codesign" <<'EOF'
#!/bin/zsh
app="${@[-1]}"
for _ in {0..$(( ${FAKE_CODESIGN_WAIT:-0} * 2 ))}; do
  if [[ "$(cat "$app/../../../worktree" 2>/dev/null)" != "$PWD" ]]; then
    print -r -- "stolen $PWD" >>"$FAKE_SWIFT_LOG"
    break
  fi
  (( ${FAKE_CODESIGN_WAIT:-0} )) && sleep 0.5
done
exit 0
EOF
chmod +x "$bin/swift" "$bin/codesign"

make_repo() {
  local dir="$1"
  mkdir -p "$dir/Tools/release" "$dir/Tools/icon" "$dir/Resources/UnifiedDev.icon" "$dir/Sources"
  cp "$ROOT"/Tools/{dev-build.sh,build-queue.sh,fast-cache.sh,guard.sh,preview-clean.sh} "$dir/Tools/"
  cp "$ROOT/Tools/release/codesign-identity.sh" "$dir/Tools/release/"
  cp "$ROOT/Tools/icon/dev-tint.py" "$dir/Tools/icon/"
  cp "$ROOT/Resources/Info.plist" "$dir/Resources/"
  cp "$ROOT/Resources/UnifiedDev.icon/icon.json" "$dir/Resources/UnifiedDev.icon/"
  print -r -- '#!/bin/zsh
cd "$(dirname "$0")/.."
swift build -c debug --product UnifiedDev' >"$dir/Tools/build.sh"
  chmod +x "$dir/Tools/build.sh"
  print -r -- '.build/' >"$dir/.gitignore"
  for name in A B C; do print -r -- "let $name = \"$name\"" >"$dir/Sources/$name.swift"; done
  git -C "$dir" init -q -b main
  git -C "$dir" add -A
  git -C "$dir" -c user.name=t -c user.email=t@t commit -qm init
}

run_build() {
  local dir="$1" name="$2"
  shift 2
  ( cd "$dir" && env -u CI -u GITHUB_ACTIONS "$@" PATH="$bin:$PATH" UD_BUILD_QUEUE=0 UD_BUILD_JOBS=0 \
    UD_BUILD_QUEUE_POLL=0.1 UD_FAST_CACHE_DIR="$fast" FAKE_SWIFT_LOG="$work/swift.log" FAKE_REPO="${dir:t}" \
    zsh Tools/dev-build.sh --fast --no-install ) >"$work/$name.out" 2>&1
}

build() {
  sleep 1
  run_build "$@" || fail "$2: dev-build.sh failed: $(tail -5 "$work/$2.out")"
}

last_build() { grep "^repo=$1 " "$work/swift.log" | tail -1; }
compiled() { last_build "$1" | sed 's/.*compiled=//'; }
key() { printf '%s' "$1" | shasum | cut -c1-12; }
binary() { cat "$1/caches/$(key "$2")/build/debug/UnifiedDev.app/Contents/MacOS/UnifiedDev"; }
sources() { cat "$1"/Sources/*.swift(N); }
dead_lock() {
  zsh -c 'exit 0' &
  local dead=$!
  wait "$dead" || true
  print -r -- "pid=$dead started_at=Mon Jan  1 00:00:00 2024| slug=gone" >"$1"
}

make_repo "$work/a"
git -C "$work/a" worktree add -q "$work/wt1" -b one
git -C "$work/a" worktree add -q "$work/wt2" -b two
git -C "$work/a" worktree add -q "$work/wt3" -b three
git -C "$work/a" worktree add -q "$work/wt4" -b four
make_repo "$work/b"
repo_a="$fast/$(key "$(git -C "$work/a" rev-parse --path-format=absolute --git-common-dir)")"
repo_b="$fast/$(key "$(git -C "$work/b" rev-parse --path-format=absolute --git-common-dir)")"
bench_a="$repo_a/bench/src"

build "$work/wt1" wt1-first
check "a worktree with no cache and no seed builds cold" 'grep -q "build cache: cold" "$work/wt1-first.out"'
check "the cold build compiles every source" '[[ "$(compiled wt1)" == "A.swift B.swift C.swift" ]]'
check "the build runs on the bench of its repository" '[[ "$(last_build wt1)" == *"cwd=$bench_a "* ]]'
check "the bench is parked back as the worktree's cache" '[[ ! -e "$repo_a/bench" && -f "$repo_a/caches/$(key "$work/wt1")/built" ]]'

print -r -- 'let B = "changed in two"' >"$work/wt2/Sources/B.swift"
print -r -- 'let D = "only in two"' >"$work/wt2/Sources/D.swift"
rm "$work/wt2/Sources/C.swift"
build "$work/wt2" wt2-first
check "a new worktree is seeded from the warm cache of another" 'grep -q "build cache: seeded from $work/wt1" "$work/wt2-first.out"'
check "the seeded build compiles only what differs" '[[ "$(compiled wt2)" == "B.swift D.swift" ]]'
check "the seeded build is made of the new worktree's sources" '[[ "$(binary "$repo_a" "$work/wt2")" == "$(sources "$work/wt2")" ]]'
check "the seed's own cache is left as it was" '[[ "$(binary "$repo_a" "$work/wt1")" == "$(sources "$work/wt1")" && -f "$repo_a/caches/$(key "$work/wt1")/build/debug/objects/C.o" ]]'

build "$work/wt1" wt1-again
check "a worktree goes back to its own cache, not the newest" 'grep -q "build cache: this worktree.s own" "$work/wt1-again.out"'
check "its own cache compiles nothing new" '[[ -z "$(compiled wt1)" ]]'
check "and holds its own sources after another worktree used the bench" '[[ "$(binary "$repo_a" "$work/wt1")" == "$(sources "$work/wt1")" ]]'

build "$work/b" b-first
check "another repository never seeds from this one" 'grep -q "build cache: cold" "$work/b-first.out" && [[ "$(compiled b)" == "A.swift B.swift C.swift" ]]'
check "another repository has a root of its own" '[[ "$repo_a" != "$repo_b" && -f "$repo_b/caches/$(key "$work/b")/built" ]]'
check "each root names the repository it belongs to" '[[ "$(cat "$repo_b/repository")" == "$(git -C "$work/b" rev-parse --path-format=absolute --git-common-dir)" ]]'

print -r -- /somewhere/else.git >"$repo_b/repository"
if run_build "$work/b" b-foreign; then
  fail "a root claimed by another repository was used"
else
  check "a root claimed by another repository is refused" 'grep -q "belongs to /somewhere/else.git" "$work/b-foreign.out"'
fi

build "$work/wt3" wt3-unseeded UD_FAST_SEED=0
check "UD_FAST_SEED=0 starts a new worktree cold" 'grep -q "build cache: cold" "$work/wt3-unseeded.out"'

print -r -- 'let A = "one, again"' >"$work/wt1/Sources/A.swift"
print -r -- 'let A = "two, again"' >"$work/wt2/Sources/A.swift"
sleep 1
builders=()
for name in wt1 wt2; do
  run_build "$work/$name" "$name-together" FAKE_SWIFT_SLEEP=1 FAKE_CODESIGN_WAIT=8 &
  builders+=($!)
done
together=0
for pid in "${builders[@]}"; do wait "$pid" || together=1; done
check "two worktrees building at once both finish" '(( together == 0 ))'
check "two worktrees never compile on the bench at once" '! grep -q "^overlap" "$work/swift.log"'
check "the bench stays with a build until it has signed what it built" '! grep -q "^stolen" "$work/swift.log"'
check "each keeps its own sources" '[[ "$(binary "$repo_a" "$work/wt1")" == "$(sources "$work/wt1")" && "$(binary "$repo_a" "$work/wt2")" == "$(sources "$work/wt2")" ]]'

orphan="$repo_a/caches/$(key "$work/wt3")"
mv "$orphan" "$repo_a/bench"
build "$work/wt1" wt1-orphan
check "a cache a stopped build left on the bench goes back to its worktree" '[[ -f "$orphan/built" ]] && grep -q "returning the cache" "$work/wt1-orphan.out"'

mkdir -p "$repo_a/bench/src"
print -r -- unknown >"$repo_a/bench/owner"
dead_lock "$repo_a/bench.lock"
build "$work/wt1" wt1-stray
check "a bench lock left by a dead build is taken over" '[[ "$(binary "$repo_a" "$work/wt1")" == "$(sources "$work/wt1")" && ! -e "$repo_a/bench.lock" ]]'
check "a bench with no known owner is discarded, not parked" '[[ ! -e "$repo_a/caches/unknown" ]] && ! grep -q "returning the cache" "$work/wt1-stray.out"'

half="$repo_a/caches/$(key "$work/wt1").removing.99"
cp -R "$repo_a/caches/$(key "$work/wt1")" "$half"
print -r -- "half removed" >"$half/worktree"
touch "$half/built"
build "$work/wt4" wt4-first
check "a cache half way through removal is never a seed" 'grep -q "build cache: seeded from $work/wt1" "$work/wt4-first.out" && ! grep -q "half removed" "$work/wt4-first.out"'
rm -rf "$half"

legacy="/tmp/unifieddev-dev-fast-$(key "$work/wt2")"
mkdir -p "$legacy/build"
( cd "$work/wt2" && UD_FAST_CACHE_DIR="$fast" zsh Tools/preview-clean.sh ) >"$work/clean-wt2.out" 2>&1 || fail "preview-clean failed: $(cat "$work/clean-wt2.out")"
check "preview-clean removes the worktree's cache and log" '[[ ! -e "$repo_a/caches/$(key "$work/wt2")" && ! -e "$repo_a/caches/$(key "$work/wt2").log" ]]'
check "preview-clean removes the cache of the old layout" '[[ ! -e "$legacy" ]]'
check "preview-clean leaves the other worktrees' caches" '[[ -f "$repo_a/caches/$(key "$work/wt1")/built" && -f "$orphan/built" ]]'

mv "$orphan" "$repo_a/bench"
dead_lock "$repo_a/bench.lock"
( cd "$work/wt3" && UD_FAST_CACHE_DIR="$fast" zsh Tools/preview-clean.sh ) >"$work/clean-wt3.out" 2>&1 || fail "preview-clean failed: $(cat "$work/clean-wt3.out")"
check "preview-clean removes this worktree's cache from a bench nobody holds" '[[ ! -e "$repo_a/bench" && ! -e "$repo_a/bench.lock" ]]'
check "and leaves the other worktrees' caches" '[[ -f "$repo_a/caches/$(key "$work/wt1")/built" && -f "$repo_a/caches/$(key "$work/wt4")/built" ]]'

print -r -- "pid=$$ started_at=$(LC_ALL=C TZ=UTC0 ps -o lstart= -p $$ | tr -s ' ' | sed 's/^ //; s/ $//')| slug=wt1" >"$repo_a/caches/$(key "$work/wt1").lock"
if ( cd "$work/wt1" && UD_FAST_CACHE_DIR="$fast" zsh Tools/preview-clean.sh ) >"$work/clean-wt1.out" 2>&1; then
  fail "preview-clean removed a cache whose build is running"
else
  check "preview-clean refuses while the worktree's build runs" '[[ -f "$repo_a/caches/$(key "$work/wt1")/built" ]] && grep -q "left alone" "$work/clean-wt1.out"'
fi

(( failures == 0 )) || { print -r -- "$failures failed"; exit 1; }
