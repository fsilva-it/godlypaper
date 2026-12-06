import AppKit
import CoreGraphics

/// Stable identity for a display across replug/reboot, derived from the
/// display hardware UUID. Runtime window bookkeeping uses `CGDirectDisplayID`
/// (cheap, unique per session); persistence uses `DisplayKey`.
public struct DisplayKey: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

/// Value snapshot of one attached display. `NSScreen` object identity is
/// recreated on display reconfiguration, so nothing holds an `NSScreen`.
public struct DisplaySnapshot: Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let key: DisplayKey
    public let frame: CGRect
    public let scale: CGFloat

    public init(id: CGDirectDisplayID, key: DisplayKey, frame: CGRect, scale: CGFloat) {
        self.id = id
        self.key = key
        self.frame = frame
        self.scale = scale
    }
}

@MainActor
public protocol DisplayTopologyProviding {
    func current() -> [DisplaySnapshot]
}

/// Production topology source: `NSScreen.screens`.
@MainActor
public struct ScreenTopologyProvider: DisplayTopologyProviding {
    public init() {}

    public func current() -> [DisplaySnapshot] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.displayID else { return nil }
            return DisplaySnapshot(
                id: id,
                key: DisplayKey(forDisplayID: id),
                frame: screen.frame,
                scale: screen.backingScaleFactor
            )
        }
    }
}

extension NSScreen {
    public var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }
}

extension DisplayKey {
    /// Display hardware UUID when available; falls back to the session-scoped
    /// display ID (mirrored/virtual displays can lack a UUID).
    public init(forDisplayID id: CGDirectDisplayID) {
        if let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() {
            self.init(rawValue: CFUUIDCreateString(nil, uuid) as String)
        } else {
            self.init(rawValue: "displayid-\(id)")
        }
    }
}
