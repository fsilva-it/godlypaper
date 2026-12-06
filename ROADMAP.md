# Roadmap

## Shipped (v0.1 core)
- Video wallpapers (HEVC hardware decode, ~2% CPU playing, ~0% paused)
- Web/HTML wallpapers with the Wallpaper Engine web API shim
  (`wallpaperPropertyListener`, property inspector, WE `project.json` import)
- Per-display wallpapers surviving replug/reboot
- Power governance: occlusion/fullscreen pause (dual-signal), battery policy,
  lock/sleep/screensaver, playback watchdog
- Mission Control / lock-screen still-frame mirroring
- Library with drag-drop import (`.godlypaper`, WE folders, bare media)
- Community gallery (PR-moderated, sha256-verified, zero-infra)
- Notarized DMG + Homebrew tap + Sparkle auto-update pipeline

## Phase 2 — visual & audio parity
- Metal shader wallpapers (Shadertoy import via GLSL→MSL)
- Audio-reactive: Core Audio process taps (macOS 14.2+) feeding the WE
  128-float spectrum API in the shim + shader uniforms
- Media now-playing listeners (experimental — no public macOS API)
- Playlists & scheduling (interval, time of day, on login)

## Phase 3 — power-user control
- Per-app pause rules (bundle-id based)
- `godlypaperctl` CLI + `godlypaper://` URL scheme
- Per-Space wallpapers (experimental)

## Phase 4 — exploratory
- Native open scene format + editor-lite (NOT WE `.pkg` compatibility — see
  docs/ARCHITECTURE.md for the rationale)
- Lock-screen live wallpaper via the private WallpaperExtensionKit, behind an
  off-by-default flag, macOS 26+ only
