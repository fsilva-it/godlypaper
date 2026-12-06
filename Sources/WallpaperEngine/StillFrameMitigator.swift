import AppKit
import Foundation

/// Mission Control, Space thumbnails, and the login screen composite the
/// *system* wallpaper — a desktop-level window is invisible there. Mitigation:
/// capture a representative still from each display's renderer and set it as
/// the system desktop picture, so those surfaces match the live wallpaper.
/// The user's original wallpaper is remembered and restored when the live
/// wallpaper is cleared.
@MainActor
public final class StillFrameMitigator {
    private let stillsDirectory: URL
    private let defaults: UserDefaults
    private static let originalsKey = "originalDesktopImagePaths"

    public init(
        stillsDirectory: URL? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self.stillsDirectory = stillsDirectory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GodlyPaper/Stills", isDirectory: true)
    }

    /// Captures stills from the given surfaces and applies them as the system
    /// desktop picture for the matching screens.
    public func updateStills(
        for surfaces: [(snapshot: DisplaySnapshot, renderer: any WallpaperRenderer)]
    ) async {
        try? FileManager.default.createDirectory(at: stillsDirectory, withIntermediateDirectories: true)
        for (snapshot, renderer) in surfaces {
            guard let screen = Self.screen(for: snapshot.id) else { continue }
            rememberOriginalIfNeeded(for: screen, key: snapshot.key)
            guard let image = await renderer.captureStill() else { continue }
            let url = stillsDirectory.appendingPathComponent("\(sanitized(snapshot.key)).jpg")
            guard Self.writeJPEG(image, to: url) else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    /// Restores the user's original wallpaper on every screen we changed.
    public func restoreOriginals() {
        var originals = storedOriginals()
        for screen in NSScreen.screens {
            guard let id = screen.displayID else { continue }
            let key = DisplayKey(forDisplayID: id)
            guard let path = originals[key.rawValue] else { continue }
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) {
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
            originals.removeValue(forKey: key.rawValue)
        }
        defaults.set(originals, forKey: Self.originalsKey)
    }

    // MARK: - Internals

    private func rememberOriginalIfNeeded(for screen: NSScreen, key: DisplayKey) {
        var originals = storedOriginals()
        guard originals[key.rawValue] == nil else { return }
        guard let current = NSWorkspace.shared.desktopImageURL(for: screen) else { return }
        // Never record our own still as the "original".
        guard !current.path.hasPrefix(stillsDirectory.path) else { return }
        originals[key.rawValue] = current.path
        defaults.set(originals, forKey: Self.originalsKey)
    }

    private func storedOriginals() -> [String: String] {
        defaults.dictionary(forKey: Self.originalsKey) as? [String: String] ?? [:]
    }

    private func sanitized(_ key: DisplayKey) -> String {
        key.rawValue.replacingOccurrences(of: "/", with: "_")
    }

    private static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.displayID == displayID }
    }

    private static func writeJPEG(_ image: CGImage, to url: URL) -> Bool {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }
}
