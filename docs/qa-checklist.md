# Manual QA Checklist (run before each release)

Dev machine: single-display MacBook — use **BetterDisplay** virtual displays
for the multi-display rows. Items marked ⚡ were live-verified during
development and regress rarely.

## Core
- [ ] ⚡ Apply video → loops muted UNDER desktop icons, above system wallpaper
- [ ] ⚡ Apply web wallpaper → renders, properties apply live from inspector
- [ ] ⚡ Quit + relaunch → assignments restore (per-display included)
- [ ] Login-item relaunch after reboot restores silently (no windows)
- [ ] Double-click `.godlypaper` file imports

## Power (watch the menu status line + Activity Monitor)
- [ ] ⚡ Fullscreen app in front → wallpaper pauses, CPU ~0%
- [ ] Un-fullscreen → resumes within ~2s
- [ ] Lock screen (Ctrl-Cmd-Q) → paused; unlock → resumes
- [ ] `pmset sleepnow`, wake ×5 → still playing (watchdog)
- [ ] Low Power Mode on → pauses (default policy); off → resumes
- [ ] Battery policy "Keep playing" honored on battery
- [ ] Screensaver start/stop → pause/resume

## Displays
- [ ] Plug external display → wallpaper appears there (assignment fallback)
- [ ] Different wallpaper per display; unplug/replug → assignments survive
- [ ] Resolution change → window resizes without flicker/teardown
- [ ] Clamshell close/open with external display

## Mission Control / lock screen
- [ ] ⚡ Still frame mirrors to system wallpaper (Mission Control matches)
- [ ] Clear Wallpaper → original system wallpaper restored

## Gallery
- [ ] ⚡ Browse, install, apply seed wallpaper end-to-end
- [ ] Corrupt a cached zip sha → install rejected with clear error
- [ ] Airplane mode → gallery shows cached index, app fully functional

## Distribution (clean user account)
- [ ] DMG opens with standard first-open dialog only; `spctl -a -vv` accepted
- [ ] `brew install --cask godlypaper` (own tap)
- [ ] Sparkle update vX → vX+1 completes and relaunches
- [ ] `xcrun stapler validate` passes on app and DMG

## Soak
- [ ] 24h with scheduled sleep cycles → zero frozen wallpapers (watchdog log)
