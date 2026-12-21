# Vidrio

Native macOS terminal (Swift 6.1, AppKit, SwiftPM) that tiles panes into a grid. See README.md for features.

## Commands

```sh
make run      # build and launch
make test     # run the test suite (Swift Testing)
make install  # build, sign and copy to /Applications
swift build   # quick compile check
```

- Clone with `--recurse-submodules`; `Vendor/SwiftTerm` is a fork used as a local package.
- `Package.swift` points the test target at the Command Line Tools Testing framework via `unsafeFlags`. Remove or adjust them on a machine with Xcode.
- `make install` replaces `/Applications/vidrio.app` with a build of the checkout; `make update` pulls first. There is no auto-updater and no release pipeline.

## Layout

- `Sources/Vidrio/`: app entry (`AppDelegate`, `TerminalViewController`, `TransparentWindow`).
- `Grid/`: tiling layout, drag/merge/tear-off sessions, spring animation (`GridViewController`, `GridLayout`).
- `Panes/`: agent state, attention center, subagent panes and header, find bar, link detection.
- `Palette/`, `Shortcuts/`, `Settings/`, `Greeter/`, `Themes/`, `Workspaces/`.
- `Tests/VidrioTests/`: Swift Testing suites. Pure logic (layout, parsing, status) is unit tested; AppKit controllers mostly are not.
- `docs/superpowers/`: design specs and implementation plans.

## Conventions

- Everything in the repository (code, comments, commit messages, docs) is written in English.
- Settings apply live; avoid requiring a restart.
- Pane lifecycle bookkeeping (`panes`, `columns`, `focusedIndex`) lives in `GridViewController`; keep add, adopt, detach and tear-off consistent when changing one.
- Agent status reaches panes through OSC 7771 and Claude Code hooks (`AgentState`, `AttentionCenter`).
