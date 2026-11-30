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
chats included, for one that opened a pull request:

- a shell call whose command runs `gh pr create` or `bkt pr create`, directly or inside
  `bash -lc '...'`, or
- a tool whose name ends in `create_pull_request`, which is how a GitHub MCP server names it.

The call counts only when its result was seen and was not an error or a refusal, and only when the
result names this pull request's number (`/pull/<n>` on GitHub, `/pull-requests/<n>` on Bitbucket)
or names no number at all. A create that answered with another pull request's link opened that
one, not this one. When several calls qualify, the latest wins.

The agent and model are those of the chat at the moment of the call, read from the chat's segments
(see `CHAT-SEGMENTS.md`): a chat that Claude Code started and Codex continued names Codex for a
create Codex ran. The chat's title and the workspace's name come with them.

When no call qualifies, the tab says **By hand or outside Unified Dev** and names no agent. That is
also what it says when the chat that opened the pull request has since been deleted, or when its
transcript was pruned: the tab reports what the transcript shows and never fills a gap.

## Which tests ran

`TestCommand.recognise` decides whether a shell command is a test run. It splits the command line
on `&&`, `||`, `|`, `;`, `&` and newlines, keeping quotes, unwraps `bash -lc` and `zsh -lc`, steps
over environment assignments and wrappers such as `timeout`, `env`, `bunx`, `npx`, `uv run` and
`bundle exec`, and recognises among others `./Tools/test-core.sh` (any `*test*.sh` script),
`make test` and `make test-*`, `swift test`, `go test`, `cargo test` and `cargo nextest`,
`bun test`, `npm test`, `npm run test*`, `pnpm` and `yarn` likewise, `php artisan test`, `pest`,
`phpunit`, `pytest`, `python -m pytest`, `jest`, `vitest`, `rspec` and `xcodebuild test`. A command
that merely mentions a test, `git commit -m "test: ..."` or `grep test`, is not one.

Each command is shown once, at its latest run, with how many times it ran. Claude Code's `Bash`,
Codex's `Shell` and the terminal tools of Grok and Antigravity, which the app records as `Bash`, are
all read the same way.

### Passed, failed, or not seen

A result is shown only when the command's own exit was seen.

| What the transcript holds | What the tab says |
| --- | --- |
| A clean result for a command whose exit is the tests' exit | Passed |
| An error result for a bare test run | Failed |
| An error result where something else in the command could have failed first, `swift build && swift test` | The command failed, perhaps before the tests |
| A clean result behind a pipe without `pipefail`, `\|\| true`, a later `;` or a trailing `&` | Exit hidden by a pipe or a later command |
| No result at all | No result seen |
| A Claude Code call with `run_in_background` | Ran in the background, result not seen |
| A refused tool call | Not run, the tool call was refused |

Only the first row is ever green. `swift test | tail -20` exits with `tail`'s status, so a clean
exit there says nothing about the tests, and the tab does not read the printed summary to guess.

### Current or stale

Each run is compared with the committer time of the branch's last commit, read with
`git log -1 --format=%ct HEAD` in the worktree. A run that started at or after that time is **after
the last commit**; one that started before it is **stale, before the last commit**, and drawn in
the warning colour whatever its result. When git cannot answer, the run says **last commit unknown**
rather than current.

## Where it lives

| Concern | File |
| --- | --- |
| Splitting a command line | `Sources/Core/Transcript/ShellCommandLine.swift` |
| Is this a test, and does its exit speak for it | `Sources/Core/Transcript/TestCommand.swift` |
| Pairing tool uses with results | `Sources/Core/Transcript/TranscriptToolCall.swift` |
| Who opened the pull request | `Sources/Core/GitHub/PullRequestCreation.swift` |
| The whole answer | `Sources/Core/GitHub/PullRequestProvenance.swift` |
| Reading it from the store and git | `Sources/Core/GitHub/PullRequestProvenance+Reading.swift` |
| The words and colours | `Sources/Core/Presentation/PullRequestProvenanceWording.swift` |
| The tab | `Sources/UnifiedDev/Views/Inspector/PullRequestProvenanceView.swift` and `PullRequestProvenanceForm.swift` |

The tab rereads every fifteen seconds while it is open. `--pull-request-provenance-probe <dir>` on a
debug build renders the form offscreen in light and dark for three cases: an agent's pull request
with current green tests, one with failed, hidden and stale runs, and one opened by hand.
