# Agent CLIs

Ground truth for the Agents settings screen, read off this machine on 2026-08-18, and later where a
section gives its own date. Verified, not guessed. Anything not listed here should be treated as
unknown rather than invented.

## Security rule

`~/.claude.json` and `~/.codex/auth.json` contain live credentials: OAuth access tokens, refresh
tokens and possibly an API key. Unified Dev reads them ONLY to show non-secret, derived facts (email,
organisation, plan, auth method, expiry). A token must never be rendered in the UI, written to a
log, put on the pasteboard, or included in an error message. When a field is missing, say
"unknown", never fall back to printing raw file contents.

## Detection

| Agent | Executable | Version command | Observed output |
| --- | --- | --- | --- |
| Claude Code | `claude` | `claude --version` | `2.1.234 (Claude Code)` |
| Codex | `codex` | `codex --version` | `codex-cli 0.147.0` |
| Grok | `grok` | `grok --version` | `grok 1.0.24 (68e414c661e3) [alpha]` |
| Antigravity | `agy` | `agy --version` | `1.5.9` |
| Cursor | `cursor-agent` | `cursor-agent --version` | not installed here |
| OpenCode | `opencode` | `opencode --version` | not installed here |

Resolve the executable through `Shell.which(_:)`, which already augments PATH for a GUI launch.
The observed output is the shape to parse and not a version to match: the installed CLIs move
weekly, the figures above were already behind within weeks, and Grok has since been read at 1.0.70.
Two of the six are not installed on this machine, so "not installed" is a first-class state and has
to look deliberate, not broken.

## Claude Code

Account facts live in `~/.claude.json` under `oauthAccount`. Relevant keys, all optional:

- `emailAddress`, `displayName`, `organizationName`
- `organizationType` (observed `claude_max`), `organizationRateLimitTier` (observed
  `default_claude_max_20x`), `billingType` (observed `stripe_subscription`), `seatTier`,
  `organizationRole` (observed `admin`)

The plan's name is one decision, `ClaudeAccountFiles.plan`, and every screen that names a plan reads
it. It takes the subscription and the tier from `oauthAccount` first, because the CLI refreshes that
object from the server, and from `claudeAiOauth` in `~/.claude/.credentials.json` only for a field
`oauthAccount` lacks, because that file can stay untouched for weeks while the plan moves. The
subscription limits the tier: `AgentAccountReader.claudePlan` lets `*_max_20x` read as Ultra and
`*_max_5x` as Max only on a `claude_max` subscription or when no source names a subscription, so
Team, Enterprise and Pro keep their own names whatever tier they carry. The login method is that name in a sentence: "Claude Ultra account".
The usage panel asks the same decision and falls back to `get_usage` only when neither file answers:
that answer carries `subscription_type` and, in the schema shipped with CLI 2.1.309, no tier, so on
its own it reads a 20x account as Max. A `subscription_type` of `null` means an API key or third-party
session, which names no plan whatever account is on disk. An `ANTHROPIC_API_KEY` in the app's
environment does not change that, because every launch clears it, so the files still describe the session. A
`CLAUDE_CONFIG_DIR` the app itself was started with does not count: a launch with no account unsets
it, so that session runs under `~/.claude` and its files are the default ones.
An `ANTHROPIC_API_KEY` in the app's environment is cleared from every launch, the default account's
included, so Settings does not show it as the login: `AgentAccountEnvironment.reachesTheAgent` reads
it through the same rule that clears it. Config file to offer for opening: `~/.claude/settings.json` (a symlink into
the user's dotfiles here, so resolve symlinks before revealing it).

Login command: `claude auth login`. Agent sign-in runs in an embedded terminal sheet, using the
same `LoginTerminalSession` as GitHub sign-in. It launches the detected executable directly,
without controlling Terminal.app or requiring Automation permission. The sheet supports retry,
cancellation, and copying the command to run elsewhere. Account details refresh when the command
exits and when the sheet closes. Signing in with another account changes the CLI's shared login.

### Claude in Chrome

The CLI's Claude in Chrome integration drives the owner's own Chrome, with its sign ins, through
the Claude extension. It is off unless `--chrome` is passed: with no flag the `system/init` event of
CLI 2.1.322 lists no `mcp__claude-in-chrome__*` tool, even with `tengu_chrome_auto_enable` set in
`~/.claude.json`. With the flag the same event lists twenty such tools and a `claude-in-chrome`
entry in `mcp_servers` with `"status":"connected"`, under `-p`, under `--strict-mcp-config` and next
to the bridge's `--mcp-config` alike. That was measured against an API endpoint that refuses every
connection, so the init event arrived and no turn was paid for.

When the integration cannot load the turn still runs and the server is simply missing from
`mcp_servers`. Two cases were measured: an `ANTHROPIC_API_KEY` in the environment, because the
integration needs a claude.ai sign in, and a `CLAUDE_CONFIG_DIR` with nothing in it. Whether the
extension is installed cannot be read from disk instead: the CLI writes the native host manifest
into every Chromium browser's `NativeMessagingHosts` whether or not the extension is there, and the
Chrome profile holding the extensions is refused to other processes by privacy protection.

So the switch is the owner's, in Settings > Agents on the Claude Code row, stored as
`agent.claudeCode.chrome` and off by default, because these tools open tabs in the owner's browser.
The choice is part of `AgentRunnerFingerprint`, so turning it either way retires a chat's running
agent on the next message sent to it and starts one with or without `--chrome`. An orchestrator
never receives the flag, because these tools would act in signed in tabs that its tool guard does
not cover: `ClaudeChrome.launches` refuses it when the agent is built, reading the role the way
`orchestratesAtLaunch` does, which counts an unreadable workspace as an orchestrator. The init event is the discovery: `ClaudeChromeNotice.missing` compares what the process
was launched with against what loaded, and the runner stores one notice row per running agent saying why
the tools are absent. A server still `pending` is not reported. A chat run in the terminal gets the
same flag through `interactiveArguments`, read when the terminal launches it. A workspace an
orchestrator starts is an ordinary workspace and gets the flag under its own permission mode.

## Codex

`~/.codex/auth.json` keys: `auth_mode` (observed `chatgpt`), `OPENAI_API_KEY` (null here),
`last_refresh`, and `tokens` with `access_token`, `refresh_token`, `id_token`, `account_id`.

The readable facts are claims inside `tokens.id_token`, a JWT. Split on ".", base64url decode the
SECOND segment, parse as JSON. Do NOT verify the signature and do not pretend to: this is display
only, and the CLI is the thing that actually authenticates.

Claims: `email`, `name`, `exp` (expiry, seconds since epoch), and a nested object under the key
`https://api.openai.com/auth` holding `chatgpt_plan_type` (`prolite` and `plus` have both been
observed),
`chatgpt_account_id`, `chatgpt_subscription_active_until`, `organizations`.

So: Provider `openai`, Plan from `chatgpt_plan_type` through `AgentAccountReader.codexPlan`, which
names `prolite` "Pro 5x", `pro` "Pro 20x" and `self_serve_business_prolite` "Business Premium" and
title cases anything else, so `plus` reads as "Plus", Auth from `auth_mode`
(`chatgpt` reads as "ChatGPT login", `apikey` as "API key"), Account from `email`.

`exp` is not read as the state of the session, and nothing read from this file is. The token it
dates lasts about an hour and the CLI refreshes it silently, so reading it said the session had
expired under a session that worked. Whether a login still stands is asked of the CLI itself,
through `codex login status`, and the answer is what the account card shows.

That file is only where the login lives in Codex's file mode. The CLI has other auth storage modes,
which keep it in the system keychain, and `codex doctor` prints the one in use as
`auth storage mode`, `File` on this machine on 2026-10-24. Unified Dev does not run it to find out:
`CodexAuthStorageMode` reads `~/.codex/config.toml` for `cli_auth_credentials_store` and
`features.secret_auth_storage`. With neither set it is file mode; any value but `file` for the first
or `false` for the second, or a mention of either it cannot place, counts as the keychain. In that
mode a separate `CODEX_HOME` does not keep a login apart, so no second account is offered. The
keychain modes have not been driven here, so how they behave is unmeasured. See
[A second account per process](#a-second-account-per-process).

Config file: `~/.codex/config.toml`. Login command: `codex login`.

## Grok

Account facts live in `~/.grok/auth.json`, a map of issuer keys to credential objects. Relevant
keys, all optional, on each credential object:

- `email`, `first_name`, `auth_mode`, `expires_at`

That shape was read once, with Grok 1.0.24. Grok 1.0.70, which replaced it on this machine, was
measured on 2026-11-07 for where the login goes and what the CLI answers, not for the keys inside
the file, so whether the current version writes the same keys is not confirmed.
`AgentCatalog.decodeGrokAuth` looks for these, and for `name` when there is no `first_name`, and leaves
out any fact whose key it does not find.

`key` and `refresh_token` are live credentials and must never be rendered. `refresh_token` is read
all the same, for its presence alone: `expires_at` in the past means only that the hourly token
aged out, and the CLI refreshes it silently, so the sign-in warning is held back while a refresh
token is there. A file holds one credential object per issuer, and the one read is the first by
sorted key that carries a name or an email, so two sign-ins do not make the reading wander between
launches.

Whether a login still stands is asked of the CLI, as it is for the other two. `grok models` runs
no turn, opens no browser and answers in under a second; it exits 0 whether or not there is a login,
so the exit status says nothing and the line that names the login is what is read, wherever it falls: "You are logged in with
grok.com." or "You are authenticated via ..." is a session, "You are not authenticated." is none,
and anything else is no answer. `AgentAccountLiveness` asks it under the account's own `GROK_HOME`,
which is why a profile can sign in to a Grok account of its own. The account card reads the email
and first name from that directory's `auth.json`, and shows an expiry only when there is no refresh
token to renew it.

An `XAI_API_KEY` in the app's environment is cleared from every launch in the same way, so with no
auth file Grok shows as installed rather than signed in with that key. Config file to offer for opening: `~/.grok/config.toml`.

Login command: `grok login`.

## Antigravity

Nothing under `~/.gemini` is read. Whether the CLI is signed in is asked of it instead: `agy models`
prints the model list and exits 0 when it is, and exits 1 with "Please sign in to view available
models" on stderr when it is not. `AntigravityModelList.read` makes that one decision, and the
same command, read by the same function, is the model list the composer offers. They are two
separate runs, so a network failure can reach one and not the other. The
card says "Google sign in" and names no account, because nothing the CLI prints names one.

Login command: `agy`, with no arguments, which is what the CLI's own signed out message asks for. Only the default account is offered: the login follows `HOME`
and no narrower variable moves it, so a second directory cannot hold a second account. See
`ANTIGRAVITY.md`.

The usage panel and the menu bar show two weekly limits, Gemini and Claude (the group Claude shares with GPT-OSS), read from
`agy -p /usage --output-format json`, which runs no turn. The mark is the silhouette of the
official icon at antigravity.google/favicon.svg, without its colour fill.

## Cursor and OpenCode

Not installed here, so nothing about their auth files is verified. Detect the binary and show the
version if present. Do NOT invent an auth file format for them: show "Connected" only when there
is real evidence, otherwise show that the CLI was found and leave the account block out. Cursor's
config directory is `~/.cursor` (exists here, holds `hooks.json`). OpenCode's is `~/.opencode`
(absent here).

## Which agents a profile can sign in to

A profile signs in to an account of its own only for an agent whose login can be moved into a
directory of its own by one variable, and whose CLI says, without cost and without a browser,
whether that directory holds a login. Claude Code, Codex in its file mode and Grok have both. The
others were measured on 2026-11-17, each pointed at an empty temporary directory, with no login run
and no credential read, and `AgentAccountRoster.isolationDoubt` gives each its own reason.

| CLI | Moves its login | Says whether a directory holds one | Offered |
| --- | --- | --- | --- |
| Grok 1.0.70 | `GROK_HOME` | `grok models`, first line | yes |
| Antigravity 1.5.9 | only `HOME` | `agy models`, exit status | no |
| Cursor | not installed; `CURSOR_CONFIG_DIR` moves `cli-config.json`, the login is not documented to follow | `agent status`, output not documented | no |
| OpenCode | not installed; `XDG_DATA_HOME` or `OPENCODE_DB` move the database that holds its logins | `opencode auth list`, output not documented | no |

Antigravity answers "Please sign in" and exits 1 under an empty `HOME`, and still lists its models
with `GEMINI_HOME`, `GEMINI_CLI_HOME`, `ANTIGRAVITY_HOME`, `AGY_HOME` or `XDG_CONFIG_HOME` pointed at
empty directories, so `HOME` is the only thing that moves its login. A separate `HOME` would also
move the git, ssh and shell configuration of every tool the agent runs, which is not an account.
Cursor and OpenCode are read from their documentation alone, because neither binary is on this Mac;
they stay refused until a measurement says what their status commands print.

## A second account per process

Read off this machine on 2026-10-24, with Claude Code 2.1.309 and Codex 0.157.0 installed, Claude
Code's keychain rows again on 2026-11-08, and the
Grok column on 2026-11-07 with Grok 1.0.70, which the first reading could not reach because the
binary was absent. This is the other half of the detection table above: not where the session lives,
but whether a second one can be pointed at per process, and what happens to a turn already running
when it changes. Where the paragraphs below say "both CLIs" or "neither CLI" they mean Claude Code
and Codex, which were driven at length; what was asked of Grok is the paragraph under the table and
nothing more.

| | Claude Code | Codex | Grok |
| --- | --- | --- | --- |
| Variable that moves the config directory | `CLAUDE_CONFIG_DIR` | `CODEX_HOME` | `GROK_HOME` |
| Where the session lands | the login keychain, per directory (below) | `$CODEX_HOME/auth.json` | `$GROK_HOME/auth.json` |
| Where the identity lands | `.claude.json` beside the config directory for the default account, inside it for any other | the same `auth.json` | the same `auth.json` |
| Second session per process | yes, total isolation | yes, total isolation, in file mode | yes, one home at a time; parallel processes not driven |
| Keeps the login in the keychain | yes | no, unless its keyring mode is on | no |
| Enumerates or switches accounts | no subcommand does either | no subcommand does either | no subcommand does either |

Grok was measured on 2026-11-07 with Grok 1.0.70, which the earlier reading could not do because
the binary was absent. `grok du` under a fresh `GROK_HOME` reports `Disk usage for $GROK_HOME` and
creates that directory, so the variable moves the home. The login follows it: `grok models` answers
"You are logged in with grok.com" under the real home and "You are not authenticated" under the
fresh one, in the same shell and seconds apart. That second answer is also what rules the keychain
out, since a login read from a shared keychain would have reached the fresh directory too. No
`auth.json` is written until a login happens there. `grok login` and `grok logout` are the only auth
subcommands; neither lists accounts nor switches between them.

Where Claude Code's login goes was measured again on 2026-11-08 with Claude Code 2.1.309, with a
stand-in `security` first on `PATH` and a throwaway `HOME`, so that no real entry was read. Under a
`CLAUDE_CONFIG_DIR`, a login lives in the login keychain, in two generic password entries:
`Claude Code-credentials-<digest>` for the OAuth session and `Claude Code-<digest>` for a managed API
key. The digest is the first eight hex digits of the SHA-256 of the value of the variable in Unicode
NFC, with no other normalising: a trailing slash or a symbolic link gives another digest. The
account attribute is `$USER`, or the login name when that is unset or empty, or `claude-code-user`
when the result holds anything but letters, digits, `.`, `_` and `-`. `claude auth status` answered
`loggedIn: true` from a stand-in entry under exactly that name and false under any other, and
`claude auth logout` deletes both entries. The default account has no digest, and is never touched.

Removing a Claude Code account deletes those two entries of that account's directory, after its
folder, through `AgentAccountRemoval`, and an entry that cannot be deleted is named to the owner.
The rule is the CLI's and can change with it, so a later version may keep its login under a name this
one does not reach.

This reading wrote no `.credentials.json`; the code still reads one where a folder has it. The
paragraphs that follow are the reading of 2026-10-24.

Both CLIs were driven with an empty config directory and with one holding nothing but the copied
session file. Empty answers "not logged in" while the default directory keeps answering that it is;
the copied session file alone is enough to answer that it is logged in. Claude Code's only lock is
`$CLAUDE_CONFIG_DIR/.claude.json.lock`, inside the directory, so two directories share no lock and
three processes ran in parallel without contention. In that reading neither CLI read the keychain,
which the measurement above contradicts for Claude Code. `codex doctor` reports
`auth storage mode: File` here; the binary also carries a keyring mode, which is off on this machine
and therefore unmeasured, so the mode has to be read rather than assumed.

Two measured facts make `claude auth status` the wrong thing to ask. Its identity comes from the
environment before the config directory: a directory holding no identity at all still answered with
the real email and organisation until `CLAUDE_CODE_USER_EMAIL`, `CLAUDE_CODE_ACCOUNT_UUID` and
`CLAUDE_CODE_ORGANIZATION_UUID` were removed from the environment, and `Shell.baseEnvironment`
passes the whole of the app's environment to its children. And `loggedIn` means present and
unexpired, not usable: a forged, invalid token answered `loggedIn: true` with a subscription type,
because the plan is read out of the file rather than from the server. So Unified Dev reads the
identity out of the directory itself, through `AgentAccountIdentity`, and never asks the CLI who it
is. `AgentAccountHome` is the directory, and `AgentAccountHome.identityPath` carries the one
asymmetry above.

What this does not buy, and what Unified Dev does with it today. Neither CLI lists accounts, so there
is nothing on the machine to enumerate: an account can only ever be a directory something already
knows about, and sweeping the disk for credential files to discover more would be hunting for
secrets. Whether an account still works cannot be known without using it. And a config directory is
fixed at `exec`, so changing the account of a live session means relaunching the process with
`--resume`: the turn in flight is lost and the next one runs on the new account.

That was written before accounts shipped, when Unified Dev read exactly one directory per CLI and
had no list to choose from. It creates a directory per account now, points a launch at one through
`CLAUDE_CONFIG_DIR`, `CODEX_HOME` or `GROK_HOME`, and offers the list wherever an account can be
chosen. A launch with no account unsets its own provider's variable rather than keep the one Unified
Dev was started with, through the same `AgentAccountEnvironment` decision for a terminal, a headless
turn, a probe and a sign-in, so it runs under the CLI's own directory, which is also the default
account the spend screen and the roster show. What is written above is why it cannot go further than that, not a description of what it
does. The spend screen still groups by the directory a transcript sits under, which is why it can
show spend from a config directory that has since been changed or removed, as historic spend under
no account it knows.

## What Unified Dev can actually run

Claude Code, Codex, Grok and Antigravity. The stream-json protocol in `PROTOCOL.md` is Claude
Code's and `AgentRunner` speaks it; the JSON-RPC app-server protocol in `CODEX.md` is Codex's and
`CodexRunner` speaks it; ACP is spoken by `ACPRunner` for the last two, over
`grok agent --no-leader stdio` as `GROK.md` describes and over `agy acp` as `ANTIGRAVITY.md`
describes. What differs between those two CLIs, the launch, the shape of a config value, the
session `_meta` and the mode, is `ACPDialect`, and nothing else in the ACP client asks which agent
it is talking to. All four answer to `SessionRunner`, and `AgentKind.canRunWorkspaces` is
the one place that decides which backends a chat can be started on. Cursor and OpenCode are
detected and configurable and neither has a runner, so neither is offered anywhere a chat is
started. The UI must say so plainly rather than implying a connected CLI is a usable backend.

## Background priority

With "Give my apps priority over agents" on, under Settings, Agents, every agent CLI starts under a
background QoS clamp, and so does everything it starts in turn: the builds, test suites, git and
servers an agent runs inherit the clamp and cannot lift it. On Apple silicon that keeps them on
the efficiency cores and behind the owner's own apps. A change applies to agents started after it;
a running agent keeps the priority it started with.

The setting is off by default, because the clamp is expensive. Background priority also throttles
disk I/O, and the agent's builds and tests pay for it: `claude` ran at priority 4 rather than 31,
and `Tools/test-core.sh`, measured at that same priority through `taskpolicy -b` for #704, went
from 145 seconds to more than 1220. It is stored as
`agent.launch.background` and read through `AgentLaunchPriority`: `1` is on, and anything else,
including no value at all, is off. Version 1.3.1 shipped it on by default and stored nothing for
on, so an installation that never touched it comes back off, and so does one that turned it off
and on again there; only a choice saved since then is told apart.

When it is on there are three paths, and all of them read the same `AgentLaunchPriority.chosen`:

- **Headless** launches (Claude Code's stream-json, Codex's app-server, ACP for Grok and
  Antigravity, and the probes that start one of those for its quota or its models) all go through
  `AgentLaunch.spawn`, which sets `Process.qualityOfService = .background`. Foundation passes that
  to `posix_spawnattr_set_qos_class_np`.
- **One shot** runs of a CLI through `Shell.run`, which are Antigravity's quota and model list,
  pass the same quality of service to it.
- **Interactive** launches are run by a tmux server the app does not spawn per chat, so the
  command `AgentKind.interactiveCommand` writes puts `/usr/sbin/taskpolicy -c background` in front
  of the CLI. Only the agent is clamped; the pane's shell, and the owner's own terminals, are not.

Workspace setup scripts, the app's own git and `gh` calls and the sign in terminals are not agent
launches and keep their normal priority. Each CLI's `--version` during detection keeps it too: it
has five seconds to answer, and clamped on a loaded CI runner it did not, which left detection,
and the alias refresh that reads the same version, with no version at all.

The mechanism was chosen by measurement. A probe three levels below the launch reported its own
thread priority and the priority of a thread it created, and a `swiftc` compile of a 4,000
function file was read with `ps -M` while its `swift-frontend`, a grandchild of the launch, ran:

| Mechanism | Grandchild threads | `swift-frontend` | A descendant can lift it |
|---|---|---|---|
| none | 31 | 31 | |
| `Process.qualityOfService = .background` | 4 | 4 | no |
| `posix_spawnattr_set_qos_class_np` | 4 | 4 | no |
| `setpriority(PRIO_DARWIN_PROCESS, pid, PRIO_DARWIN_BG)` after spawn | 4 | 4 | no, but it races the child |
| `taskpolicy -b` | 4 | 4 | yes |
| `taskpolicy -c background` | 4 | 4 | no |

A descendant tried three ways out: raising a thread to `USER_INITIATED`, clearing
`PRIO_DARWIN_BG` on itself, and spawning a child with `USER_INITIATED` QoS. Only `taskpolicy -b`
gave way, to the second, because it sets the process's own darwin background state, which the
process may clear. A QoS clamp is not the process's to lift.

`AgentLaunchPriorityTests` launches `/bin/sh` through `AgentLaunch.start` and through
`interactiveCommand`, and reads the priority of the grandchild with `ps`.

## Adding a backend

For model discovery, add a source to `AgentModelSource.live`. It returns `AgentModel` values to
the composer, Settings, defaults resolution and workspace bridge. Keep protocol decoding and
ranking in the backend, and use `AgentModelCache` for concurrent fetch sharing, expiry and retry.
The shared model keeps hidden entries available for resolving stored ids while excluding them
from new selections. Model ids and effort ids remain the CLI's own strings.

A source does not have to be the CLI process. Claude Code has no command that lists models, so
`ClaudeModelSource` reads `additionalModelOptionsCache` out of `~/.claude.json`, which the CLI
rewrites on startup from what the server told it, and merges that with the four aliases every
install takes. `docs/PROTOCOL.md` records the shape as measured. A model the account cannot use
yet arrives carrying `unavailable`, which is the server's own reason and is shown beside the name
rather than dropped, because hiding it is what leaves somebody asking where their new model went.

An additional backend still needs an `AgentKind`, a `SessionRunner`, runner construction and its
protocol and permission adapters. Sharing discovery does not imply that cancellation or session
resuming work the same way. Cover those behaviours in the backend's runner tests; the shared
cache and selection rules are covered by `AgentModelCacheTests` and `AgentModelTests`.

## Registering Unified Dev in a client the owner runs themselves

Measured on claude 2.1.241 on 2026-08-23, by running the commands.

`claude mcp add [options] <name> <commandOrUrl> [args...]` takes `-e KEY=value` repeatedly and
`-s, --scope <local|user|project>`. `claude mcp add-json <name> <json>` exists as well and takes
the whole server object as one JSON string, so both shapes are a single copyable line. Unified Dev uses
`add` rather than `add-json`, because the JSON has to be quoted for the shell as well as escaped
for JSON and the result is unreadable in a settings pane, while the `add` form reads as a sentence.

The three scopes are not interchangeable and only one of them is right here. `local` is this
project on this machine, kept in `~/.claude.json` under the project's own key. `project` writes a
`.mcp.json` in the working directory, which is meant to be committed and shared with everyone who
clones the repository. `user` is the top level of `~/.claude.json` and applies to every project on
the machine. Unified Dev's coupling belongs to the owner and to no repository, so it is `user`, and that
is also the only one of the three that cannot end up in a commit carrying a live token.

The server is registered under a name derived from the running copy of Unified Dev: `unifieddev` from the
owner's install, `unifieddev-dev` from `Tools/dev-build.sh`, and anything else from the same table that
decides which Application Support directory a build may open, slugified. See
`BridgeRegistration.ownerServerName`.

It is deliberately not `unifieddev-workspace-bridge`, the name Unified Dev's own per-session `--mcp-config`
uses. That file is additive over `~/.claude.json` rather than replacing it, so a shared name would
put two entries called the same thing in one client: an agent Unified Dev launched inside a workspace
would meet its own session token and the owner's standalone token under one name.

It is also deliberately not one constant for every copy of Unified Dev, which is what it was until the
name was derived. `claude mcp add` replaces an existing entry of the same name and says nothing
about it, and `--scope user` is one file for the whole machine, so Unified Dev and Unified Dev (Dev) both handed
out a command claiming the same entry: pasting one silently evicted the other. Deriving the name
from the same table as the database directory means two builds can only collide here if they were
already sharing a database, in which case they share the token beside it too.

Nothing rewrites an entry left over from before that change. Somebody who ran the older command
still has `unifieddev-owner-bridge` in `~/.claude.json`, and no copy of Unified Dev answers to that name any
more, so nothing here recognises it as its own. The Settings pane says so and offers
`claude mcp remove --scope user unifieddev-owner-bridge`.

A session already running does not pick the server up. Start a new one.

The command is offered in two places and generated in one. `BridgeRegistration.ownerAddCommand`
builds it; `CommandLineOffer` draws it, the warning about `.mcp.json` included, for both the
welcome window's command line step and Settings > Command Line. The welcome step is where somebody meets
it, because nobody browses a settings tab they do not know exists, and the pane is where they go
back for it and where Regenerate lives. The step is offered only when there is something to offer:
`BridgeUserRegistration` reads the `mcpServers` table at the top level of `~/.claude.json` and
compares the entry under this copy's name against the shim path, socket and token it would hand
out today. Anything but a match is offered, an unreadable file included.

### The one thing Unified Dev does write there

The entry holds an absolute path to the shim inside the bundle, it is written once, and nothing
re-derives it. The owner moved Unified Dev from `~/Applications` to `/Applications` and every agent
started from his own terminal failed from that moment, saying the bridge was down and naming a
path that no longer existed. Per-session registrations were fine throughout, because
`BridgeRegistration.shimPath` derives the shim from the running executable each time; only the
durable entry went stale.

`BridgeUserRegistrationRepair` puts that one string back, on launch, and touches nothing else. It
rewrites only an entry under **this copy's own** name whose `UD_BRIDGE_SOCKET` and
`UD_BRIDGE_TOKEN` are exactly the pair this instance mints, whose `command` names a file called
`bridge`, and where that path no longer exists. The socket and token pair is the proof of
authorship: the socket comes from the database path through `TmuxSessions.fingerprint` and the
token is minted beside that database, so no other copy of Unified Dev can produce it. Anything else,
including the legacy `unifieddev-owner-bridge` entry, an entry somebody aimed at another Unified Dev on
purpose, and an entry whose shim is still installed, is left exactly as it was. The write is
atomic and puts the file's mode back, because it holds a live OAuth token.

The token is not refreshed by the repair. A move cannot make it stale, and a token that disagrees
means either that the entry was not minted here or that Regenerate was pressed and never
re-pasted, which is a revocation to leave standing. Both of those already show up as
`notRegistered`, so the command goes on being offered and one paste fixes them.
