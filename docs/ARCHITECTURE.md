# GodlyPaper Architecture

One SPM package, module-per-concern. Module boundaries are enforced by the
compiler through target dependencies (a target can only import what its
`Package.swift` entry declares):

```
GPCore ← WallpaperEngine ← { VideoRenderer, WebRenderer }
GPCore ← LibraryKit ← GalleryKit
GodlyPaperUI → (all of the above)
GodlyPaperApp (executable) → composition root, wiring only
```

| Module | Responsibility | AppKit? |
|---|---|---|
| `GPCore` | Models, settings, WE project parser | never |
| `WallpaperEngine` | Desktop windows, display topology, pause/power governance, renderer contract | yes |
| `VideoRenderer` | AVFoundation looping playback + watchdog | yes |
| `WebRenderer` | WKWebView + Wallpaper Engine web API shim (M3) | yes |
| `LibraryKit` | Folder-per-item library, import pipeline, assignments (M4) | no |
| `GalleryKit` | Gallery index client, verified downloads (M5) | no |
| `GodlyPaperUI` | All SwiftUI views | yes |

## Rules

- **Renderer isolation (the XPC seam):** everything the engine tells a
  renderer is a `RendererCommand`; everything a renderer reports is a
  `RendererEvent`. Both are `Codable`. Nothing above a renderer may hold a
  reference to its view, player, or web view — only `DesktopWindowManager`
  touches `renderer.view`. This lets renderers move to helper processes later
  without an engine rewrite.
- **One renderer instance per display.** `AVPlayerLayer`/`WKWebView` are never
  shared across screens.
- **Displays are values.** Runtime keying by `CGDirectDisplayID`, persistence
  by `DisplayKey` (display hardware UUID). Never hold an `NSScreen`.
- **Reimplement, don't copy.** Techniques from other projects (Hazel, Plash,
  Backdrop, Wallnetic, Muro) are reimplemented from documentation/observation.
  Copying code requires GPL-compatible licensing and attribution.

## The desktop window technique

`WallpaperWindow` is a borderless `NSWindow` at `kCGDesktopWindowLevel + 1`
(above the system wallpaper, below desktop icons) with collection behavior
`[.canJoinAllSpaces, .stationary, .fullScreenNone, .ignoresCycle]` and
`ignoresMouseEvents = true`. Consequences:

- The wallpaper follows the user across Spaces and never appears in
  Mission Control, the app switcher, or fullscreen Spaces.
- Mission Control / lock screen show the *system* wallpaper — mitigated by
  the still-frame extractor (`NSWorkspace.setDesktopImageURL`) in M2.
- Clicks pass through, so macOS's "click wallpaper to reveal desktop" keeps
  its native behavior.

## Build system

Plain SPM. No Xcode project is checked in — the Command Line Tools are enough:
`Scripts/build_app.sh` assembles `build/GodlyPaper.app` (Info.plist with
`LSUIElement`, ad-hoc signature) from the `swift build` product. Release
signing/notarization is CI-only (`release.yml`, M6). Contributors who prefer
Xcode can `open Package.swift`.

## Milestones

M0 scaffold ✓ → M1 video on the desktop → M2 multi-display + power →
M3 web renderer + WE shim → M4 library UI → M5 community gallery →
M6 notarized distribution. Post-1.0: Metal shaders, audio-reactive
(Core Audio taps), playlists, CLI, native scene format. Full plan and
research rationale live in the project plan (see repo discussions).
