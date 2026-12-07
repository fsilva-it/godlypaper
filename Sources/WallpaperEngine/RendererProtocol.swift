import AppKit
import GPCore

/// Everything the engine tells a renderer, and everything a renderer tells
/// the engine, crosses this Codable boundary. The only non-Codable touchpoint
/// is `view` embedding, isolated inside `DesktopWindowManager`. This is the
/// seam that lets renderers move into helper processes (XPC) later without an
/// engine rewrite: nothing above a renderer may hold its view or its player.
public enum RendererCommand: Codable, Sendable, Equatable {
    case play
    case pause
    case setFitMode(FitMode)
    case setMuted(Bool)
    case setVolume(Double)
    /// User-property deltas for web wallpapers (delivered to the page through
    /// the Wallpaper Engine shim's `applyUserProperties`).
    case applyProperties([String: WEPropertyValue])
    case reload
    /// Sent after wake/unlock: verify playback is really advancing and
    /// recover if the underlying player silently died.
    case healthCheck
}

public enum RendererEvent: Codable, Sendable, Equatable {
    case loaded
    case failed(message: String)
    case stalled
    case recovered
    case unrecoverable
    case log(level: String, message: String)
}

/// What a renderer is asked to present: a playable URL plus optional initial
/// user-property values (library items overlay saved values on manifest
/// defaults). Equality is identity of the *content* (type + url) — property
/// changes are applied live and must not force a rebuild.
public struct LoadedContent: Sendable, Equatable {
    public let type: WallpaperType
    public let url: URL
    public let properties: [String: WEPropertyValue]?

    public init(type: WallpaperType, url: URL, properties: [String: WEPropertyValue]? = nil) {
        self.type = type
        self.url = url
        self.properties = properties
    }

    public static func == (lhs: LoadedContent, rhs: LoadedContent) -> Bool {
        lhs.type == rhs.type && lhs.url == rhs.url
    }
}

public struct RenderContext: Sendable, Equatable {
    public let displayID: CGDirectDisplayID
    public let size: CGSize
    public let scale: CGFloat
    public let initiallyPaused: Bool

    public init(displayID: CGDirectDisplayID, size: CGSize, scale: CGFloat, initiallyPaused: Bool) {
        self.displayID = displayID
        self.size = size
        self.scale = scale
        self.initiallyPaused = initiallyPaused
    }
}

/// One renderer instance per display — an `AVPlayerLayer` or `WKWebView` is
/// never shared across screens.
@MainActor
public protocol WallpaperRenderer: AnyObject {
    var view: NSView { get }
    var events: AsyncStream<RendererEvent> { get }

    func load(_ content: LoadedContent, context: RenderContext) async throws
    func apply(_ command: RendererCommand)
    func resize(to size: CGSize, scaleFactor: CGFloat)
    /// Representative frame for the still-frame mitigation (Mission Control /
    /// lock screen show the system wallpaper, not our window).
    func captureStill() async -> CGImage?
    /// Idempotent, synchronous release of AV/WebKit resources.
    func teardown()
}

/// Registry mapping wallpaper types to renderer factories. The engine never
/// imports a concrete renderer; the app wires them at startup, and future
/// renderers (Metal shaders) slot in without touching the engine.
@MainActor
public final class RendererRegistry {
    private var factories: [WallpaperType: () -> any WallpaperRenderer] = [:]

    public init() {}

    public func register(_ type: WallpaperType, factory: @escaping @MainActor () -> any WallpaperRenderer) {
        factories[type] = factory
    }

    public func makeRenderer(for type: WallpaperType) -> (any WallpaperRenderer)? {
        factories[type]?()
    }
}
