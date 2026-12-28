# Probes

A probe is a script in `Tools/` that opens the debug app off screen and checks what it draws. Those
CI runs open it in a bundle of their own. The core suite cannot see a window that draws nothing, or a sentence a view
leaves out.

## Run by CI

The `build` job of `.github/workflows/test.yml` runs these on every pull request, after
`swift build`. A failure blocks the merge.

| Script | What it checks |
| --- | --- |
| `welcome-layout-probe.sh` | welcome navigation and window sizing |
| `about-panel-probe.sh` | what the About panel says |
| `transcript-click-probes.sh` | clicks on an answer's code blocks and the reply card |
| `form-footer-probe.sh` | settings forms whose notes come and go, and the discard alerts, through `discard-alert-probe.sh` |
| `composer-dictation-probe.sh` | the microphone in its own capsule right before the send button, at the narrowest width too |
| `window-fold-probe.sh` | the window's floor and when the sidebar folds |
| `archived-columns-probe.sh` | the columns and the drawing of a window showing an archived workspace, also when it is opened as the sidebar comes back |
| `spend-screen-probe.sh` | what the spend screen says when the accounts were not read or failed; its other states are only photographed |
| `start-hold-probe.sh` | the setting up mark |
| `archive-failure-probe.sh` | a cancelled archive leaves the window, the draft and the keyboard where they were |
| `review-run-probe.sh` | diff scrolling, comment focus and folding |

Each also runs by hand after `swift build`, for example `./Tools/archived-columns-probe.sh <directory>`.

## Run by hand

| Script | When | Why not CI |
| --- | --- | --- |
| `unbounded-height-probe.sh` | when a view asks for its ideal height with `fixedSize(vertical:)` | it needs `make preview`, a second build of the app |

A flag of the app with no script in `Tools/`, such as `--composer-probe`, is also a hand tool.

## Reading the window server

A window at alpha 0 comes back empty from ScreenCaptureKit. A probe that reads one passes
`--window-hidden` so nothing shows while the app opens, then parks its window with
`GalleryOffscreen.park` and sets its alpha to 1 before the first reading. The screen has to be
unlocked.

## Asking what is in the window

SwiftUI builds its accessibility tree only for a client that reads it, so an identifier looked up
in the window is missing on a machine that runs none. `ProbeHarness.buildAccessibilityTree` asks
for the tree from inside the app, with no permission to grant.
