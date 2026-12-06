# Contributing to GodlyPaper

Thanks for helping build the open wallpaper engine macOS deserves!

## Building

Only the **Xcode Command Line Tools** are required (full Xcode optional):

```sh
Scripts/build_app.sh        # → build/GodlyPaper.app
Scripts/test.sh             # swift-testing suite (wraps CLT quirks)
```

`swift build` / `open Package.swift` also work. The app is one SPM package;
module boundaries are enforced by target dependencies — see
`docs/ARCHITECTURE.md` before moving code across modules.

## Rules of the road

- **Reimplement, don't copy.** Techniques from other wallpaper apps are fine
  to study; code must be original or GPL-compatible with attribution.
- **The renderer seam is sacred**: nothing above a renderer touches its view,
  player, or web view. Commands/events only (`RendererCommand`/`RendererEvent`).
- Pure logic (pause reducer, coverage math, topology diff, importers) gets
  unit tests; AppKit-touching code gets an entry in `docs/qa-checklist.md`.
- Swift 6 strict concurrency, no new dependencies without discussion.
- DCO sign-off (`git commit -s`) — no CLA.

## Wallpaper submissions

Wallpapers go to the [gallery repo](https://github.com/fsilva-it/godlypaper-gallery),
not here — see its README for the PR flow.
