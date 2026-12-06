# Changelog

All notable changes to GodlyPaper are documented here. Format:
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning: SemVer.

## [Unreleased]

## [0.1.0] - 2026-09-02

First public release — the open-source Wallpaper Engine experience for macOS.

### Added
- **Video wallpapers**: gapless HEVC/H.264 loops behind the desktop icons,
  hardware-decoded (~2% CPU playing, ~0% paused), with fill/fit/stretch/center.
- **Web/HTML wallpapers** with a Wallpaper Engine web API shim
  (`wallpaperPropertyListener`, WE `project.json` auto-import, live property
  inspector) — most WE Workshop *web* wallpapers run unmodified.
- **Per-display wallpapers** that survive display replug and reboots.
- **Power governance**: pause when covered by windows or fullscreen apps
  (dual-signal occlusion detection), on lock/sleep/screensaver, and a
  configurable battery policy; playback watchdog recovers frozen players.
- **Mission Control / lock-screen still mirroring** of the live wallpaper.
- **Library** with drag-and-drop import: `.godlypaper` packages, Wallpaper
  Engine folders, bare video files, HTML folders — all traversal/zip-bomb
  hardened.
- **Community gallery**: PR-moderated registry, sha256-verified installs,
  update detection, fully offline-tolerant.
- **Menu-bar agent** UI with pause reasons, quick apply, and library window.
- Sparkle auto-updates, universal binary (Apple Silicon + Intel), launch at
  login.
