# GodlyPaper

**Open-source live wallpapers for macOS** — video and web/HTML wallpapers behind your desktop icons, with a community gallery. The Wallpaper Engine experience macOS never got, built native.

> Status: **feature-complete core** (v0.1) — video + web wallpapers, per-display
> assignments, power governance, community gallery, release pipeline. First
> notarized release pending Apple Developer enrollment. See [ROADMAP.md](ROADMAP.md).

## Why

Wallpaper Engine is Windows-only — its developers have said a macOS port is "not economically viable." The macOS alternatives are either paid, closed, video-only, or abandoned. GodlyPaper aims to be the missing piece:

- **Native Swift** — AVFoundation hardware HEVC decode (~2% CPU while playing, ~0% paused), no Electron.
- **Video + web/HTML wallpapers** — including a compatibility shim for Wallpaper Engine's documented web wallpaper JS API.
- **Power-aware** — pauses when covered by windows or fullscreen apps, on battery policy, on lock/sleep/screensaver.
- **Multi-display** — per-display wallpapers that survive replug and reboot.
- **Open community gallery** — PR-moderated, sha256-verified, no accounts, no server.
- **Distributed right** — notarized DMG + Homebrew, Sparkle auto-updates. No Gatekeeper fights.

## Build from source

Requires macOS 14+ and the Xcode Command Line Tools (full Xcode optional):

```sh
git clone https://github.com/fsilva-it/godlypaper
cd godlypaper
Scripts/build_app.sh          # → build/GodlyPaper.app
open build/GodlyPaper.app
```

`swift build` works directly (`Scripts/test.sh` wraps the test suite for
Command Line Tools setups) — the app is a plain SPM package. See
[CONTRIBUTING.md](CONTRIBUTING.md).

## Using it

Menu bar ✨ → **Choose Video…** / **Choose Web Wallpaper…** for a quick
start, or **Open Library…** for the full experience: import by drag-and-drop
(`.mp4/.mov/.m4v`, `.godlypaper` packages, Wallpaper Engine web wallpaper
folders), assign per display, tweak wallpaper properties live, and browse the
community gallery. Wallpaper Engine *scene* (`scene.pkg`) files are not
supported (yet) — web and video wallpapers from the Workshop import cleanly.

## License

[GPL-3.0](LICENSE). The wallpaper package format spec and JSON schemas are CC0.
