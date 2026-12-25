# Releasing Unified Dev

What a release takes, written from what was measured on 11 October 2026 proving the pipeline end
to end against a real Developer ID, rather than from what ought to be true.

A release is a macOS app a stranger downloads and opens. That means four things have to be true
of the bundle: it is signed with a Developer ID, the hardened runtime is on, Apple has notarised
it, and the ticket is stapled to it. Without all four, macOS refuses to open it without the
person going several clicks into System Settings, Privacy and Security. The last three are
checked by `Tools/release/package-app.sh` before it says it is done; the first is checked in full
only by the `spctl` assessment at the end.

There is one copy of that sequence, in `Tools/release/package-app.sh`. `Tools/release.sh` calls
it and so does `.github/workflows/release.yml`, on purpose: a local release and a CI release
signing differently is the kind of difference nobody notices until a user cannot open the app.

## The certificate

A **Developer ID Application** certificate, issued to team `ZF76N8225L`, valid until
**1 February 2027**. It needs a paid Apple Developer membership. Xcode, Settings, Accounts, pick
the team, Manage Certificates, plus, Developer ID Application.

The team and the date are not in this repository, so read them back off the certificate rather
than trusting this file once it is a year old:

```bash
security find-certificate -c 'Developer ID Application' -p | openssl x509 -noout -subject -dates
```

To see what this Mac holds at all:

```bash
security find-identity -v -p codesigning
```

An **Apple Development** certificate is not the one you want. That one signs for the machine it
was made on, and Apple will not notarise anything signed with it. `package-app.sh` refuses it up
front, but only when the identity is given as a name: the test is a prefix match on the string,
so an Apple Development certificate given as a fingerprint gets past it and fails later, at
notarisation or at `spctl`.

### When it expires

Issue another one. **Do not revoke the old one.** Every release already published was signed with
a trusted timestamp, so it keeps opening after the certificate behind it expires; that is what
the `--timestamp` flag in `package-app.sh` buys. Revoking is what breaks apps already in people's
hands, because revocation is not bounded by time the way expiry is. An expired certificate simply
stops signing anything new, which is all you want.

## The signing identity, and why it is a fingerprint

`UD_CODESIGN_IDENTITY` locally and the `APPLE_SIGNING_IDENTITY` secret in CI hold the
certificate's **SHA-1 fingerprint**, not its name. The name works as well, and the head of
`Tools/release/package-app.sh` says so, but the fingerprint is the value that cannot be
misspelt or re-encoded on its way to `codesign`.

A name that carries a character outside ASCII used to reach `codesign` mangled. Measured, with a
real certificate:

```
==> signing with the hardened runtime
    Contents/MacOS/sleep-helper
Developer ID Application: Kidiatoliny Gon√ßalves (ZF76N8225L): no identity found
```

`codesign` decodes its arguments in the encoding `__CF_USER_TEXT_ENCODING` names, and that is Mac
Roman unless it says otherwise, so the UTF-8 bytes of `ç` were read as `√ß`.
`Tools/release/codesign-identity.sh` exports a UTF-8 encoding before anything is signed, and
`Tools/release/tests/codesign-identity.sh` passes an accented name through `codesign` both ways to
prove it. When no identity matches, `package-app.sh` stops before the build and prints what it
searched for and what the keychain holds, each with its bytes, so a mangled name shows as one.

`APPLE_SIGNING_IDENTITY` is **optional**, and that is the trap. When it is unset the workflow
falls back to what `Tools/release/keychain.sh` reports after importing the certificate, which is
the quoted **name**. So an empty secret does not fail the build; it silently puts CI back on the
path that breaks.

Read it from the line `security find-identity` prints: the forty hex characters before the quoted
name.

```bash
security find-identity -v -p codesigning | grep 'Developer ID Application'
```

```
  2) 1234...CDEF "Developer ID Application: Your Name (ZF76N8225L)"
     ^ this
```

## The notarisation credential

`Tools/release/package-app.sh` takes one of three, tried in this order. None of them is ever
printed.

| Shape | Variables | Where it is used |
| --- | --- | --- |
| App Store Connect API key | `UD_NOTARY_KEY` (path to the `.p8`), `UD_NOTARY_KEY_ID`, `UD_NOTARY_ISSUER` | nothing stores it on the machine and it can be revoked on its own |
| Apple ID and app specific password | `UD_NOTARY_APPLE_ID`, `UD_NOTARY_PASSWORD`, `UD_NOTARY_TEAM_ID` | this is what CI uses |
| Stored keychain profile | `UD_NOTARY_PROFILE`, defaulting to `unifieddev` | this is the local shape |

One more variable is read and is easy to miss: `UD_ENTITLEMENTS`, a path to an entitlements
plist, defaulting to `Resources/Unified Dev.entitlements` when that file exists. It does not
exist, so today nothing is signed with entitlements. Adding that file is all it takes to change
that, with no edit to the script.

The notarisation credential is stored once, with an app specific password made at
appleid.apple.com:

```bash
xcrun notarytool store-credentials unifieddev --apple-id you@example.com --team-id ZF76N8225L --password <app-specific>
```

Neither setting up the certificate nor storing the credential can be scripted here, because both
are bound to an Apple ID and both need a person at the keyboard. That is why they are written
down instead.

## What CI needs

| Secret | What it holds | Checked before the build |
| --- | --- | --- |
| `APPLE_CERTIFICATE` | base64 of the exported `.p12` | yes |
| `APPLE_CERTIFICATE_PASSWORD` | the password it was exported with | yes |
| `APPLE_ID` | the Apple ID that notarises | yes |
| `APPLE_PASSWORD` | an app specific password for it | yes |
| `APPLE_TEAM_ID` | `ZF76N8225L` | yes |
| `APPLE_SIGNING_IDENTITY` | the certificate's SHA-1 fingerprint, for the reason above | **no** |

The `Check everything needed is configured` step runs before the toolchain and the build, and
loops over the first five. A missing one of those costs a second rather than a build. The sixth
is not in that loop, for the reason in the previous section.

Two more are optional. `RELEASE_TOKEN` lets the changelog commit push to a protected branch, and
`DISCORD` is the webhook the release is announced on.

`Tools/release/keychain.sh` makes a keychain that exists only for the length of the job, imports
the `.p12` into it with the partition list set so `codesign` is not left waiting for a
confirmation dialog nobody will ever see, and deletes it in a step that runs even when the build
failed. It refuses to run outside CI, because importing a certificate and rearranging the
keychain search list on somebody's own machine is not a thing a release script should do by
accident. `UD_ALLOW_KEYCHAIN_OUTSIDE_CI` opts out of that refusal, and the reason it exists is to
test the script rather than to use it.

## Proving it locally

This is the command that proved the pipeline, and it is the one to run before trusting a change
to any of it. It publishes nothing.

```bash
UD_CODESIGN_IDENTITY=<fingerprint> UD_NOTARY_PROFILE=<profile> ./Tools/release.sh --tag v1.0.0 --no-dmg
```

`--tag` stamps the version and nothing else. The commit is a positional argument, defaulting to
`HEAD`, so the command above builds what is checked out; `./Tools/release.sh v1.0.0 --tag v1.0.0`
builds the tag.

It adds a detached worktree at that commit, so nothing uncommitted and nothing from a concurrent
build can reach something being sent to another person, stamps the version, signs every nested
piece before the bundle itself with the hardened runtime on, verifies, zips with `ditto`, sends
it to Apple, waits, staples the ticket onto the app, zips again and leaves the result in `dist/`.

The line that says it worked is the `spctl` assessment, a few lines before the end:

```
dist/...: accepted
source=Notarized Developer ID
```

`--no-dmg` skips the disk image, which doubles the notarisation wait. Leave it off when the image
itself is what you are checking.

### What it checks that is easy to get wrong

- The notarisation **status**, not the exit code. `notarytool` exits 0 for a submission it
  accepted, waited on, and was told was Invalid, so the JSON decides.
- The ticket is stapled to the app and the app is zipped **again** afterwards. Without that, the
  receiver has to be online the first time they open it.
- The disk image carries a notarisation ticket of its own, and stapling the app inside it does
  not put one there. Gatekeeper assesses the file that was downloaded.
- The image is assessed with `--type open` rather than `--type execute`, because a disk image is
  a document being opened. Assessing the app inside instead passes happily on an image that was
  never notarised.

## The asset name is a contract

The workflow publishes `unified_dev_<version>_aarch64.zip`, and that is exactly the name the
updater in an installed copy looks for. It is built once in `SoftwareUpdate.assetName(for:)` and
once in the `Sign, notarise and staple` step of `.github/workflows/release.yml`.

**If one of the two changes, the other changes in the same pull request.** A release whose zip is
named anything else is a release every installed copy reports as having no download for this Mac,
and it will say so for as long as it stays the latest release.

The disk image, `unified_dev_<version>_aarch64.dmg`, is the artefact a person downloads from the
website, with the artwork and the drag to Applications window. The zip holds the same signed and
stapled bundle, and is what the updater takes.

## Publishing

Pushing a tag is what publishes, and only a tag shaped `v1.2.3` or `v1.2.3-something` starts the
workflow at all. Anything else is pushed and ignored.

The version is not chosen, it is derived, with the same arguments the workflow uses:

```bash
git-cliff --config cliff.toml --use-branch-tags --bumped-version
```

The workflow refuses a stable tag that disagrees with that. One wrinkle: `cliff.toml` skips
`docs`, `style`, `test`, `ci` and `chore`, so a range of nothing else derives the version that is
already released, and the workflow then expects the patch above it instead. Its error message
says which tag it wanted.

A breaking commit, `feat!:` or a `BREAKING CHANGE:` footer, derives the next major, so mark a
commit breaking only when somebody running a published release would feel the break. Undoing work
that no release carried does not count, and neither does a database migrated by a newer release
that an older one then refuses: that is a downgrade warning in the release notes, not a break.
The owner decides when the next major comes.

A commit already on a release branch that was marked breaking by mistake is excused by name in
`commit_preprocessors` in `cliff.toml`, which rewrites that one message before git-cliff reads it,
and it is then listed as what it is. Four are excused so far. `870b8712` (#434) undid #374, which
never shipped. `f1c119b8` and `5f328fed` (#460) removed `CodexAccount.isExpired`, the `now`
parameter of `codexDetails`, `AgentAccountEnvironment.givesADirectory` and an initialiser of
`AgentAccountPanel.Owner`, all of them internal to `Core` with no caller outside this repository,
so nobody running v1.1.3 feels anything: the `!` was the habit of a published library applied to a
target that is not one. `2ef4dd81` (#498) keeps the owner's browser panes out of the agents' tools,
and v1.2.1 shipped it as a fix under a reworded message: an agent losing a pane it was never meant to
reach is the defect being fixed, not a break for anybody running the app, and the commit body says
what agents now have to do instead. `Tools/release/tests/breaking-bump.sh` holds both halves, that each excused
commit derives no major and that any other break after a 1.x tag still derives 2.0.0, and the
`lint` job runs it.

The same mechanism excuses a feature from the minor. `d8c58634` on `release/1.3.1` is the cherry-pick of
`fa9cad05`, a scenario that seeds the preview app for the quick search panel: nobody running the app
gets anything from it, so 1.3.1 lists it as the `test` it is. The pattern names the cherry-pick's
trailer, so the original on `develop` stays a feature and reaches 1.4.0.
`42f68712` on `release/1.3.2` reads a shipped licence as headings, paragraphs and links, and exists
only so the Acknowledgements window of #754 shows its licences as text rather than markup. It is
part of that fix and adds nothing anybody asked for, so 1.3.2 lists it as the `fix` it is, on every
line it reaches. `Tools/release/tests/excused-feature.sh` holds every half.

A commit already published is kept out of a later section by its full sha, with a `{ sha = "...",
skip = true }` rule at the head of `commit_parsers` in `cliff.toml`. It is needed when a patch
release took a cherry-pick: the original on `develop` is not in that tag's history, and merging the
release back does not put it there, so git-cliff counts it again. Nineteen are skipped for 1.4.0,
seven that 1.3.1 published and twelve for the nine that 1.3.2 did, three of which reached `develop`
as two copies. Ten more are the second copy of an entry new in 1.4.0: `ca311f76` joined a rewritten
line of the same commits to the `develop` their pull requests had merged into. `fa9cad05` is not one
of them, for the reason above. A fix committed on the release branch itself needs no rule, provided
the branch reaches `main` and `main` reaches `develop` by merge commits and never by a squash: the
tag is then in `develop`'s history, and so is everything it published. Merge the last patch release
back before the minor is tagged, and run `Tools/release/changelog-check.sh` after it.
`Tools/release/tests/published-entries.sh` holds the 1.4.0 list against the real history up to
`8b286355`, and `Tools/release/tests/changelog-check.sh` runs it.

A preprocessor also carries a note the owner has to read in the release itself. `ae66b779` turns
"Give my apps priority over agents" off by default, and 1.3.1 stored nothing for on, so everyone who
had it on comes back with it off. Its entry in 1.3.2 says so and says where to turn it on again,
because the notes are written by the workflow and published without a pause to edit them.
`Tools/release/tests/upgrade-notice.sh` holds that the entry carries the note.

An excuse is for a mistake already merged, not a way to keep marking commits breaking and waving
them through. Removing a symbol nothing outside the repository can import is not a break in the
first place, and the commit should say so before it lands.

A tag carrying a prerelease part, `v1.0.0-rc.1`, skips the version check and publishes as a
GitHub prerelease, which installed copies never offer.

Tags are cut on the release branch `release/X.Y.Z`, on `main`, or on a maintenance line `N.x`.
Never on `develop` or a work branch. What the workflow actually tests is that the tagged commit
is contained in one of those branches, and it only tests it on a tag push, so a rebuild by hand
never applies it.

```bash
git tag v1.0.0 && git push origin v1.0.0
```

Then watch it, with `gh run watch`. The `target` job pins the commit the tag names, and the `tests`
job runs `.github/workflows/test.yml` on that commit. Nothing else starts until its `lint`, `build`
and `test` jobs have all passed there. On a tag push a red answer stops that run before it creates a
draft, so the version number is not spent: fix the branch, then force the unpublished tag onto the
fixed commit and force push it, which starts a new run. A run by hand tests the tag it was given in
the same way, but its draft and changelog commit already exist. The `release` job builds that same
pinned commit, and refuses to attach or publish if the tag has moved since.

The `changelog` job writes the tag's own section, and nothing else, into `CHANGELOG.md` on the line
the tag was cut on, unless that line already carries a newer release, commits it there, and creates
the GitHub Release as a draft with that tag's own notes. The `release` job builds on a macOS 26 runner, signs, notarises, staples,
attaches both the zip and the disk image, and only then publishes the draft.

The section is `git-cliff --use-branch-tags --current --strip header`, run on the tagged commit, and
`Tools/release/changelog-section.sh` puts it above the newest section of the branch's
`CHANGELOG.md`. Every other byte of the file stays as it is on the branch: the header, and every
section of an earlier release, including the corrections made to them by hand. A rerun for a tag
that was moved before it was published replaces that tag's own section rather than adding a second
one, and a version with no entries leaves the file untouched. So does a section git-cliff heads with
another version: the script is told the tag and writes nothing else. Nothing regenerates the whole file,
because git-cliff rebuilds every past section from history, and history is exactly what those
corrections work around. A push of the commit that fails leaves the branch without the
section, and no later tag writes it, so add it by hand.

`Tools/release/changelog-check.sh` refuses a release branch whose generation would change a section
already published. It writes the next version's section into `HEAD`'s `CHANGELOG.md` the same way
and compares every section of `CHANGELOG.md` on `origin/main` and on `HEAD` with what comes out,
byte for byte. A section that differs or is missing is named with the ref it was compared against,
and is restored from that ref before the tag, never regenerated. Two sections are left out of the
comparison: one whose tag is not in `HEAD`'s history and is of another major than the last tag
behind `HEAD`, which is how a
maintenance line sees the next major, and on `HEAD` the section of the version about to be written, which a first run
for a tag since moved left there.

The order is forced. Immutable Releases is on for this repository, so a release is sealed the moment
it is published and an upload to it answers `HTTP 422: Cannot upload assets to an immutable release`.
A run that fails after the `tests` job leaves a draft nobody else can see, though the tag and the
changelog commit are already public.

Do not delete or move a published tag. To finish a tag whose release is still a draft, run the
workflow by hand with `workflow_dispatch` and that tag; it attaches the files and publishes without
touching the changelog. It publishes as not Latest, so set that by hand with
`gh release edit <tag> --latest` when the tag is the newest stable one. A published release cannot
take new files, so a broken one is followed by a new version. `gh run rerun <id> --failed` on a run whose release is
already published skips the upload with a warning and carries on to the announcement. A full rerun
stops at the changelog job, which refuses to replace a published release.

## Landing a release: merge commit, never squash

A release reaches `main` and comes back to `develop` through pull requests, and every one that
carries history is merged with **Create a merge commit, never squash**. A squash leaves the base
with the right tree and none of the history, so the tag stops being reachable from it. That is
what happened to v1.3.1: #735, #736 and #734 were squashed, and `main` and `develop` each ended on
a single-parent commit that holds neither the release nor `v1.3.1`.

| Pull request | Method |
| --- | --- |
| `fix/*` or `feat/*` holding only its own work, into `release/X.Y.Z` or `develop` | squash, as usual |
| any head that brings in another line's commits, such as `main` synced into `release/X.Y.Z` through a `fix/*` branch | merge commit, never squash |
| `release/X.Y.Z` into `main` | merge commit, never squash |
| `merge/X.Y.Z-into-develop` into `develop` | merge commit, never squash |
| `milestone/*` into `develop` | merge commit, never squash |
| `main` straight into `develop` | merge commit, never squash |

`branch-policy.yml` lets only a known work prefix such as `fix/*` or `chore/*` into a release
branch, so `main` is synced into one through a branch of that kind, and that is the pull request
the table's second row is about.

`Tools/release/merge-method.sh` decides which pull requests carry history: a head named
`release/*`, `merge/*`, `milestone/*`, `main`, `master` or `develop` in this repository rather
than a fork, or a head holding a commit that `main`, `master`, a `release/*` or `milestone/*`
branch or `develop` already holds and the base does not. The check names the first of those
lines, in that order, so a sync of `main` names `main` even though `develop` holds it too after
every merge-back. That second rule is what catches #735, a `fix/*` head that merged `main` in,
and a fix cut from `main` for a release that does not hold `main` yet. A fix brought up to date
with its own base by the Update branch button, or one that pulled its own remote, holds nothing
of another line and stays free to squash.
`Tools/release/tests/merge-method.sh` holds both halves.

The **Merge Method** check names the line a pull request brings in. If that line is not one the
base should receive, `develop` reaching a release branch above all, the pull request is wrong and
is not merged by any method.

What it can and cannot do is set by GitHub, not by the script. A pull request check runs before
anybody picks a merge method, so no check can refuse a squash. A ruleset can, through the allowed
merge methods of its pull request rule, but a ruleset matches the target branch and never the
head, so it cannot keep squash for `fix/*` and refuse it for `merge/*` on the same branch.

- **`main` is prevented**, once its ruleset allows the merge commit alone. Only `release/*`
  merges there, so nothing is lost by it. That ruleset is a repository setting the owner applies.
- **`develop`, `release/*` and `milestone/*` are only detected.** The **Merge Method** workflow warns on the pull
  request, and on the push that lands it fails with the pull request, the reason and the commands
  that repair it. The repair merges the pull request's head into the branch again with
  `git merge -s ours --no-ff`, through a pull request merged with a merge commit: the tree stays
  exactly as it is, including anything that landed after the squash, and the history and the tag
  become reachable again. A commit whose message says `[skip ci]` skips the check, so a squash
  whose body carries those words is not seen.

## Closing the issues a release fix fixes

GitHub closes an issue from `Closes #n` only when the pull request merges into the default branch,
which is `develop`. A fix for a patch release merges into `release/X.Y.Z`, so without help its
issue stays open until the merge-back, and a squashed merge-back closes none of them: that is how
nine issues of 1.3.1 had to be closed by hand.

`.github/workflows/close-issues.yml` closes them when the fix lands. It runs on a pull request
closed into a `release/*` or `milestone/*` branch, does nothing unless it was merged, and runs with
`issues: write` and `pull-requests: read` and nothing more. It skips a pull request from a fork,
whose token could not close anything. It closes each issue as completed with
the comment `Fixed by #<pr> in release/X.Y.Z; ships in vX.Y.Z.`, or for a milestone
`Fixed by #<pr> in milestone/<name>; ships when that milestone is released.`, and leaves alone an
issue that is already closed, a number that is a pull request, and a number it cannot read. An
issue it fails to close is reported, the rest are still tried, and the run then fails. A release
branch named other than `release/X.Y.Z` or `release/X.Y.Z-<prerelease>`, the versions
`release.yml` builds, fails the run before anything is closed, and only when there is an issue to
close. It never reopens anything.

`Tools/release/closing-issues.sh` decides which issues those are. It takes the pull request's
`closingIssuesReferences` when GitHub recorded any, and otherwise reads the body for
`close`, `closes`, `closed`, `fix`, `fixes`, `fixed`, `resolve`, `resolves` or `resolved`, in any
case and with or without a colon, each followed by `#n`, `owner/name#n` or an issue URL. Every
issue needs its own keyword, as on GitHub: `Closes #4, #5` closes #4 alone. A reference inside a
code span, a fenced or indented code block, a fence inside a quote or a list item, or an HTML
comment, which is where a pull request template keeps its examples, is not read. That is the part
of Markdown a body uses for examples, not all of it, so a body with an unusual layout is worth
reading before the merge. Only issues of this repository are returned.
`Tools/release/tests/closing-issues.sh` holds it, and the `lint` job runs it.

The issues of a fix from a fork wait for the merge-back as before, and so do those of a fix merged
before the workflow reached its base branch. A pull request that syncs another line into a release
branch, with a body listing old commit messages, closes every issue those messages name that is
open again; read the body of such a pull request before merging it.

## When it goes wrong

- **`No signing identity matches UD_CODESIGN_IDENTITY`.** Compare the two byte lines it prints,
  or use the fingerprint. See above.
- **Notarisation comes back `Invalid`.** The script prints Apple's submission log, which is the
  only thing that says which file was objected to. Without it the failure is a single word.
- **The build fails before anything is signed.** `Tools/release.sh` captures the compile into
  `/tmp/unifieddev-release-build.log` and prints it, because `swift build` reports errors on
  stdout and the old bare redirect threw away the only account of a failed release build.
- **`spctl` says anything other than accepted.** Do not publish it. Something in the four steps
  did not happen, and the zip reaching people unnotarised is worse than a release that did not
  happen, because the second one is obvious.
