# The pull request tab

A workspace whose branch has a pull request gets a **Pull request** tab in the inspector, between
Tasks and Checks. It answers two questions about that pull request: who opened it, and which tests
the agents ran before it went up. Everything it says is read from this Mac, from the chats of the
workspace and from git. Nothing is written to GitHub or Bitbucket: the pull request's title, body,
commits and comments carry no agent attribution, and this tab does not change that.

The tab is a grouped `Form`: an **Opened by** section and a **Tests the agents ran** section, each
row a `LabeledContent`. `PullRequestProvenanceForm` draws a `PullRequestProvenance` and decides
nothing; every decision below is in `Sources/Core` and covered by `Tests/CoreTests`.

## Who opened it

`PullRequestProvenance.build` looks through the tool calls of every chat in the workspace, archived
chats included, for one that opened this pull request:

- a shell call that runs `gh pr create` or `bkt pr create`, directly or inside `bash -lc '...'`,
  without `--help`, `-h`, `--dry-run` or `--web`, and whose own exit decides the line: nothing
  after it but `&&`, or a pipe under `set -o pipefail`, no `||` before it, and no `trap`, `exit` or
  `return` anywhere in the line, or
- a tool whose name ends in `create_pull_request`, which is how a GitHub MCP server names it.

The call counts only when its result was seen, was not an error, and **the first pull request link
it prints is this pull request's URL**, compared without case or a trailing slash: `/pull/<n>` on
GitHub, `/pull-requests/<n>` on Bitbucket. Matching the number alone is not enough, because
`gh pr create -R other/repo` prints a link with the same number on another repository, and a create
followed by `gh pr list` prints other links after its own. A result with no link names nobody, so an
MCP result that carries only a `"number"` field, and a Codex MCP call, whose result carries no text,
open nothing. When several calls qualify, the latest wins.

The agent is the one the chat was running at the moment of the call, read from the chat's
`handoff` rows (see `CHAT-SEGMENTS.md`): the last change of agent at or before the call names it,
and before the first change the agent that was left. The model is the one written on the tool call
itself, which every agent's translation records; failing that, the model the chat changed to; in a
chat that never changed agent, the chat's model as it is now, which may have been changed since the
call; and otherwise **Not recorded**. Segments are not used for this, because a segment that is entered again
keeps only its latest entry.

When no call qualifies, the tab says **By hand or outside Unified Dev** and names no agent. That is
also what it says when the chat that opened the pull request has since been deleted, or when its
transcript was pruned: the tab reports what the transcript shows and never fills a gap. A create
whose line failed after it, `gh pr create --fill && gh pr merge --auto` with the merge refused, is
not attributed either, because a create that failed prints the link of the pull request that
already exists in exactly the same way.

## Which tests ran

`TestCommand.recognise` decides whether a shell command is a test run. `ShellCommandLine` splits
the command line on `&&`, `||`, `|`, `;`, `&` and newlines, keeping quotes, leaving out comments,
heredoc bodies (`<<-` and several on one line included), here-strings (`<<<`), and the operators
inside a `$( )` or backticks, quoted or not, which stay part of the word they are in, so
`echo $(swift test)` is an `echo`, and unwraps `-c` or `-lc` of `bash`, `zsh`, `sh`, `dash` and
`fish` when the wrapper is the whole line; `bash -c '...' &` is not unwrapped, so it is not shown
at all. Each part steps over environment assignments, wrappers such as `env`, `nice`, `sudo` and
`timeout` with their flags, and launchers such as `npx`, `bunx`, `uv run` and `bundle exec`.
`command -v pytest` only looks a program up, and is not stepped over. Recognised, among others: a script whose name begins or
ends with `test` or `tests` (`./Tools/test-core.sh`, `./run-tests.sh`), `make test` and
`make test-*` (and `gmake` and `just` likewise, with `make -C dir` stepped over), `swift test`, `go test`, `cargo test` and `cargo nextest`, `bun test`, `npm test`,
`npm run test*`, `pnpm` and `yarn` likewise, `php artisan test`, `pest`, `phpunit`, `pytest`,
`python -m pytest`, `jest`, `vitest`, `rspec`, `xcodebuild test`, and `gradle`, `./gradlew`, `mvn`
and `./mvnw` with `test` or `check`. A command that merely mentions
a test (`git commit -m "test: ..."`, `grep test`), and one that runs no tests (`--no-run`,
`--collect-only`, `--listTests`, `--list`, `swift test list`, `help`, `--help`, `-h`,
`--version`, `--dry-run`, Maven's `-DskipTests` and `-Dmaven.test.skip`; `make -n` and `-q`,
`just --show`, `go test -c` and `-n`, Gradle's `-m` and `-x test`, `tox -l` and `ctest -N`), is not
one. Those words are looked for among all the arguments, a flag's value included, so `swift test --filter
help` is left out too: a run missed is better than a run that listed its tests read as passed.
Flags that take a value are stepped over with their value only to find the subcommand or the make
target, so `make -C test build` is not a test.

Each command is shown once, at its latest run, with how many times it ran. Claude Code's `Bash`,
Codex's `Shell` and the terminal tools of Grok and Antigravity, which the app records as `Bash`, are
all read the same way.

### Passed, failed, or not seen

A result is shown only when the command's own exit was seen. A clean exit means the tests passed
only when every test in the line decides the line's exit: nothing after it but `&&`, or a pipe
under `set -o pipefail`, no `||` before it, and no `trap`, `exit` or `return` anywhere in the line.
A `set -o pipefail` or `set -e` counts only when it certainly ran, that is when it starts the line or
follows a `;` or a newline, so `false && set -o pipefail; swift test | tail` keeps the pipe's exit
hidden. An error means the tests failed only when there is one test, nothing after it, and nothing
before it that could have stopped the line first: no `&&` after anything but `export`, `set`,
`unset` or a plain assignment that runs no command (`$( )` or backticks), no `set -e`, and no
command piped into the tests under `pipefail`.

| What the transcript holds | What the tab says |
| --- | --- |
| A clean result whose exit is the tests' exit | Passed |
| An error result for a test run nothing else could have failed | Failed |
| An error where something before or after the tests could have failed instead, `cd x && swift test`, `swift test \| grep FAIL` | The command failed, perhaps before the tests |
| A clean result behind a pipe without `pipefail`, `\|\| true` or any `\|\|` before the tests, a later `;`, a trailing `&`, or a second test joined by `;` or `\|\|` | Exit hidden by a pipe or a later command |
| No result at all | No result seen |
| A Claude Code call with `run_in_background`, or one moved to the background while it ran | Ran in the background, result not seen |
| A run interrupted by the owner or stopped by a timeout | Interrupted or timed out, result not seen |
| A refused tool call | Not run, the tool call was refused |
| A clean result whose output says no tests ran, a filter that matched nothing | Exited cleanly, but said no tests ran |

Only the first row is ever green. `swift test | tail -20` exits with `tail`'s status, so a clean
exit there says nothing about the tests. The printed output is read for one thing only, and only to
take a pass away: `go test -run Typo`, `cargo test typo` and `swift test --filter Typo` exit cleanly
having run nothing, so output saying `no tests to run`, `running 0 tests`, `Test run with 0 tests`
and the like turns a pass into **Exited cleanly, but said no tests ran**, unless the same output also
counts tests that ran (`10 passing`, `running 12 tests`, `5 passed`), as `cargo test` does when its
doc-tests section is empty and XCTest does beside a Swift Testing run. PHPUnit's `No tests
executed!` and Jest's `Tests: 42 skipped, 42 total` count as no tests ran. In a line with more than
one test, any such phrase is enough, since the count may belong to the other test. Go prints no
counts, so `go test ./... -run TestFoo` where some packages have no `TestFoo` reads as no tests ran
even when others passed: the cautious side. Codex reports a command
as completed even when it exited non-zero, so its exit code is read as well and a non-zero one is
an error. Grok and Antigravity report a command's status rather than its exit code; a command one of
them reports as completed is read as a clean exit.

### Current or stale

Each run is compared with the branch's last commit: the later of the committer time of the local
`HEAD` and of the pull request's head commit. When the pull request's head is not present locally,
someone pushed commits this checkout has not fetched, so the last
commit is unknown rather than taken from the stale local branch. A run that
started at or after that time is **after the last commit**; one that started before it is **stale,
before the last commit**, and its time is drawn in the warning colour whatever its result. When git
cannot answer, the run says **last commit unknown** rather than current. This compares times, not
trees: tests run just before the commit that holds exactly the tested code read as stale, and a
rebase or an amended message makes every run stale. That is the cautious side, since a run before
the last commit may have tested code that changed.

## Where it lives

| Concern | File |
| --- | --- |
| Splitting a command line | `Sources/Core/Transcript/ShellCommandLine.swift`, `ShellLineSplitter.swift` |
| Is this a test, and does its exit speak for it | `Sources/Core/Transcript/TestCommand.swift` |
| Reading tool calls and changes of agent, a batch at a time | `Sources/Core/Transcript/TranscriptToolLedger.swift` |
| Who opened the pull request | `Sources/Core/GitHub/PullRequestCreation.swift` |
| The whole answer | `Sources/Core/GitHub/PullRequestProvenance.swift` |
| Reading it from the store and git | `Sources/Core/GitHub/PullRequestProvenance+Reading.swift` |
| The words and colours | `Sources/Core/Presentation/PullRequestProvenanceWording.swift` |
| The tab | `Sources/UnifiedDev/Views/Inspector/PullRequestProvenanceView.swift` and `PullRequestProvenanceForm.swift` |

The tab rereads every fifteen seconds while it is open. The first read takes every tool call and
change of agent in the workspace's chats, but no tool results: the result of a call is read by its
reference only once the call is known to be a test or a pull request creation, so the output of
every other command is never loaded. Each later read asks the store only for calls and changes of
agent with a larger id, and the ledger keeps only what it needs, without output. Before reading, it
checks that every row it kept still exists; a rewind deletes rows and reuses their places in the
chat, so a missing row starts the reading over. `--pull-request-provenance-probe <dir>` on a debug build renders the form offscreen in
light and dark for three cases: an agent's pull request with current green tests, one with failed,
hidden and stale runs, and one opened by hand.
