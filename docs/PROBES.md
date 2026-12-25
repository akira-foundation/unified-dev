# Probes

A probe opens the built app in a bundle of its own, puts it in a state and measures what it draws. It
answers what the core suite cannot: whether a column is on screen, whether the window still draws,
whether a sentence can be read in dark mode.

Each one lives in `Tools/` and is started after a debug build:

```bash
swift build
./Tools/spend-screen-probe.sh
```

A probe opens its window with `open -g`, so it does not take the focus, and keeps its database, its
workspaces and its bundle id away from the installed app.

## Which ones run, and where

The `build` job of `.github/workflows/test.yml` runs every probe marked `CI` on each pull request, and
a failure stops the merge. One marked `by hand` is run by whoever changes what it measures. `make lint`
refuses a probe that is in no workflow and is not marked `by hand` here.

| Probe | Run | What it holds |
|---|---|---|
| `Tools/about-panel-probe.sh` | CI | what the About panel and the acknowledgements say |
| `Tools/archived-columns-probe.sh` | CI | the columns an archived workspace draws, and that the window keeps drawing |
| `Tools/form-footer-probe.sh` | CI | that a settings form keeps its rows in their cards when a note comes and goes |
| `Tools/review-run-probe.sh` | CI | diff scrolling, comment focus and the folding of a viewed file |
| `Tools/spend-screen-probe.sh` | CI | what the spend screen says for accounts read, not read and failed |
| `Tools/start-hold-probe.sh` | CI | that the setting up mark follows the terminal |
| `Tools/transcript-click-probes.sh` | CI | clicks on an answer's code blocks and the reply card |
| `Tools/unbounded-height-probe.sh` | by hand | that no sentence asks for more height than the window has. It needs `make preview`, and measures twelve views twice in each appearance |
| `Tools/welcome-layout-probe.sh` | CI | welcome navigation and window sizing |
| `Tools/window-fold-probe.sh` | CI | the window's floor and when the sidebar folds |

## Hiding the window

`--window-hidden` makes the window transparent. Use it for a probe that draws its views into a bitmap or
reads their frames.

`--window-parked` leaves the window opaque and moves it far outside every screen. Use it for a probe
that reads the window server through `WindowCapture`: a transparent window comes back from there with
nothing in it, whatever the app drew.

## What a probe has to be able to do

A probe that cannot fail holds nothing. Before one goes into the workflow, break what it measures in the
app, see it fail and say in the pull request which change made it fail. It also has to fail when it
could not measure: a capture that came back empty is a failure with its reason, never a pass.
