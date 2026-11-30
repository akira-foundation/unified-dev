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
itself, which every agent's translation records; failing that, the model the chat changed to, and
otherwise **Not recorded**. Segments are not used for this, because a segment that is entered again
keeps only its latest entry.

When no call qualifies, the tab says **By hand or outside Unified Dev** and names no agent. That is
also what it says when the chat that opened the pull request has since been deleted, or when its
transcript was pruned: the tab reports what the transcript shows and never fills a gap.

## Which tests ran

`TestCommand.recognise` decides whether a shell command is a test run. `ShellCommandLine` splits
the command line on `&&`, `||`, `|`, `;`, `&` and newlines, keeping quotes, leaving out comments,
heredoc bodies, here-strings (`<<<`) and the inside of a `$( )` within double quotes, and unwraps
`bash -lc` and `zsh -lc` when the wrapper is the whole line; `bash -c '...' &` is not unwrapped and
is never read as a pass. Each part steps over environment
assignments, wrappers such as `env`, `nice` and `timeout` with their flags, and launchers such as
`npx`, `bunx`, `uv run` and `bundle exec`. Recognised, among others: a script whose name begins or
ends with `test` or `tests` (`./Tools/test-core.sh`, `./run-tests.sh`), `make test` and
`make test-*`, `swift test`, `go test`, `cargo test` and `cargo nextest`, `bun test`, `npm test`,
`npm run test*`, `pnpm` and `yarn` likewise, `php artisan test`, `pest`, `phpunit`, `pytest`,
`python -m pytest`, `jest`, `vitest`, `rspec` and `xcodebuild test`. A command that merely mentions
a test (`git commit -m "test: ..."`, `grep test`), and one that runs no tests (`--no-run`,
`--collect-only`, `--listTests`, `swift test list`, `--help`, `-h`, Maven's `-DskipTests` and
`-Dmaven.test.skip`), is not one. Flags that take a value are stepped over with their value, so
`./gradlew build -x test` builds and is not a test.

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
`unset` or a plain assignment, and no `set -e`.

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

Only the first row is ever green. `swift test | tail -20` exits with `tail`'s status, so a clean
exit there says nothing about the tests, and the tab does not read the printed summary to guess.
Grok and Antigravity report a command's status rather than its exit code; a command one of them
reports as completed is read as a clean exit.

### Current or stale

Each run is compared with the branch's last commit: the later of the committer time of the local
`HEAD` and of the pull request's head commit. When the pull request's head is not present locally
and is not the local `HEAD`, someone pushed commits this checkout has not fetched, so the last
commit is unknown rather than taken from the stale local branch. A run that
started at or after that time is **after the last commit**; one that started before it is **stale,
before the last commit**, and its time is drawn in the warning colour whatever its result. When git
cannot answer, the run says **last commit unknown** rather than current.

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
change of agent in the workspace's chats; each later read asks the store only for rows with a
larger id, and the ledger keeps only the calls that are a test or a pull request creation, without
their output. `--pull-request-provenance-probe <dir>` on a debug build renders the form offscreen in
light and dark for three cases: an agent's pull request with current green tests, one with failed,
hidden and stale runs, and one opened by hand.
