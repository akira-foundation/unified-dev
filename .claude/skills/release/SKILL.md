---
name: unifieddev-release
description: Release Unified Dev by pushing a version tag, which generates the changelog and release notes and publishes signed artefacts on GitHub, or create signed local release artefacts. Use when asked to cut, ship, publish, or prepare a Unified Dev release.
---

# Release Unified Dev

Run app commands from this repository root. `.github/workflows/release.yml` is the pipeline and
`cliff.toml` decides how commits become the changelog. Use `gh` for GitHub.

## Publish a release

1. Establish the intended commit and version. Inspect repository status, existing tags and
   releases, and CI for that commit. Do not release uncommitted code or infer success from a
   different commit's green run.
2. Work out the version from the commits rather than choosing it: `git-cliff --bumped-version`.
   The workflow refuses a stable tag that disagrees with it. Tags use `v1.4.0`, or `v1.4.0-beta.1`
   for a prerelease, which skips that check and publishes as a GitHub prerelease.
3. Tag the commit on `release/<version>` and push the tag. Tagging and pushing publish, so only do it when
   asked to publish:

   ```sh
   git tag v<version> && git push origin v<version>
   ```

4. Watch the **Release** workflow for that tag with `gh run list`, `gh run view` and
   `gh run watch`. The `tests` job runs `test.yml` on the tagged commit and nothing else starts
   until it passes. A real failure there means fix the branch and move the unpublished tag, as
   `RELEASING.md` says, since a rerun tests the same commit; that run made no draft. The `changelog`
   job regenerates `CHANGELOG.md`, commits it to `release/<version>` and creates
   the GitHub Release as a draft with the git-cliff notes. The `release` job builds, signs,
   notarises, attaches the DMG and ZIP, publishes the draft, and posts to Discord when that secret
   is set. If it fails, inspect the
   failed job before retrying and prefer `gh run rerun <run-id> --failed`. Do not delete or move a
   published tag. `workflow_dispatch` with a tag attaches the artefacts to a release that is still a
   draft and publishes it, not as Latest, without touching the changelog, so set Latest by hand when
   it is the newest stable tag. A published release is immutable and takes no new files.
5. Verify the GitHub release notes and both assets. Installed copies update from the latest
   stable release and only accept `unified_dev_<version>_aarch64.zip` signed by the same team, so
   check that asset is there, and that `CHANGELOG.md` on `release/<version>` carries the new version. Report the release URL and the workflow result.
6. Land the release with a **merge commit, never a squash**, at every pull request that carries
   history. A squash leaves the base with the right tree and none of the history, and the tag
   stops being reachable from it.

   - `fix/*` holding only its own work, into `release/<version>`: squash, as usual.
   - `main` synced into `release/<version>` through a `fix/*` or `chore/*` branch: merge commit,
     never squash.
   - `release/<version>` into `main`: merge commit, never squash.
   - `merge/<version>-into-develop` into `develop`: merge commit, never squash.
   - `milestone/*` into `develop`: merge commit, never squash.

   The **Merge Method** workflow warns on each of these pull requests, and fails on the push when
   one was squashed anyway, with the commands that repair it. `RELEASING.md` says what is prevented
   and what is only detected.

## Package locally

`./Tools/release.sh [<ref>] [--tag <tag>] [--no-dmg]` (or `make release`) creates signed,
notarised artefacts in `dist/` from committed code. It needs a Developer ID signing identity and
notarisation credentials, and it publishes nothing. For an isolated app to test, use
`unifieddev-dev-build` instead.
