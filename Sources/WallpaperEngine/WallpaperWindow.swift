import AppKit

/// A borderless window pinned to the desktop level, one per display.
///
/// Level is `kCGDesktopWindowLevel + 1`: above the system wallpaper window,
/// still below desktop icons. `.fullScreenNone` keeps the window out of
/// fullscreen Spaces (a fullscreen app launched before us would otherwise
/// capture it). Mouse events pass through to the real desktop, so Sonoma's
/// "click wallpaper to reveal desktop" keeps working natively.
@MainActor
public final class WallpaperWindow: NSWindow {
    public init(screenFrame: NSRect) {
        super.init(
            contentRect: screenFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenNone, .ignoresCycle]
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        isReleasedWhenClosed = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        displaysWhenScreenProfileChanges = true
        contentView?.wantsLayer = true
    }

    override public var canBecomeKey: Bool { false }
    override public var canBecomeMain: Bool { false }
}
