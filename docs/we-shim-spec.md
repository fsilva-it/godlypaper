# Wallpaper Engine Web API Shim — Implemented Surface

GodlyPaper injects `we-shim.js` into every web wallpaper at document start,
emulating the [documented Wallpaper Engine web API](https://docs.wallpaperengine.io/en/web/overview.html)
so existing WE web wallpapers run unmodified. This file is the contract:
gallery authors can rely on exactly what is listed here.

## Implemented (M3)

### `window.wallpaperPropertyListener`

Define it synchronously at the end of `<body>` (same rule as WE):

```js
window.wallpaperPropertyListener = {
  applyUserProperties(props) {
    // Delta objects: only changed keys are present.
    // Each value is wrapped WE-style: props.speed.value
    if (props.schemecolor) { /* "r g b" floats, e.g. "0.2 0.5 0.9" */ }
  },
  applyGeneralProperties(props) {
    if (props.fps) { /* advisory FPS cap */ }
  },
  setPaused(isPaused) {
    // Fired when the wallpaper is occluded/on battery/locked etc.
    // GodlyPaper ALSO hides the web view when paused, which throttles
    // requestAnimationFrame — treat this as a courtesy signal.
  }
};
```

- On load, GodlyPaper reads a sibling `project.json` (WE format) and delivers
  every `general.properties` default via `applyUserProperties` (full set),
  then deltas as the user edits properties.
- Color values pass through in the format stored in `project.json`
  (WE uses `"r g b"` float strings).

### `window.wallpaperRegisterAudioListener(callback)`

Registered and accepted; the callback is **not fed yet**. Phase 2 wires
Core Audio process taps to the WE-shaped 128-float array (64 left + 64 right,
bass→treble, ~30 Hz). Wallpapers using it degrade gracefully (silence).

### Media listeners (stubs)

`wallpaperRegisterMediaStatusListener`, `…PropertiesListener`,
`…ThumbnailListener`, `…PlaybackListener`, `…TimelineListener` exist and are
safe to call; callbacks never fire (Phase 2+).

## GodlyPaper-specific behavior

- **Muted by default.** `<video>`/`<audio>` elements are force-muted as they
  start playing. Unmuting arrives with per-wallpaper audio settings (M4).
- **Local-only navigation.** Only `file:`/`about:` navigations are allowed.
  Per-wallpaper network opt-in (`web.allowNetwork`) arrives with the package
  manifest (M4).
- **Errors are captured**: `window.onerror` and shim dispatch failures are
  forwarded to the app log.
- Page → native messages use `webkit.messageHandlers.godlypaper.postMessage`;
  this channel is an internal implementation detail, not API.

## Not implemented

- `userDirectoryFilesAddedOrChanged` / `…Removed` (directory properties)
- `window.wallpaperRequestRandomFileForProperty`
- CEF-specific behaviors (WE ships Chromium; GodlyPaper uses WebKit — vendor
  prefixes and codec availability differ; WebM inside pages works, AV1 does
  not on macOS < 26)
