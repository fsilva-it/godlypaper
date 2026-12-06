import Foundation

/// The kinds of wallpaper GodlyPaper can render. `.shader` and `.scene` are
/// reserved for future phases; the manifest schema already names them.
public enum WallpaperType: String, Codable, Sendable, CaseIterable {
    case video
    case web
}

/// How wallpaper content is scaled to the display.
public enum FitMode: String, Codable, Sendable, CaseIterable {
    case fill
    case fit
    case stretch
    case center
}

/// When battery conditions should pause playback.
public enum BatteryPolicy: String, Codable, Sendable, CaseIterable {
    case keepPlaying
    case pauseOnBattery
    case pauseOnLowPowerOnly
}

/// A wallpaper in the local library. Persisted as `item.json` inside the
/// item's own folder (folder-per-item layout; there is no central index file,
/// so a torn write loses one item, not the library).
public struct WallpaperItem: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public var manifest: GPManifest
    /// Path of the thumbnail relative to the item folder, if generated.
    public var thumbnail: String?
    public var contentSizeBytes: Int64
    public var addedAt: Date
    /// The user's current property values (defaults live in the manifest).
    public var propertyValues: [String: WEPropertyValue]?
    /// Gallery provenance: slug + version installed, for update checks.
    public var gallerySlug: String?
    public var galleryVersion: String?

    public init(
        id: UUID = UUID(),
        manifest: GPManifest,
        thumbnail: String? = nil,
        contentSizeBytes: Int64 = 0,
        addedAt: Date = .now,
        propertyValues: [String: WEPropertyValue]? = nil,
        gallerySlug: String? = nil,
        galleryVersion: String? = nil
    ) {
        self.id = id
        self.manifest = manifest
        self.thumbnail = thumbnail
        self.contentSizeBytes = contentSizeBytes
        self.addedAt = addedAt
        self.propertyValues = propertyValues
        self.gallerySlug = gallerySlug
        self.galleryVersion = galleryVersion
    }

    public var title: String { manifest.title }
    public var type: WallpaperType { manifest.type }

    /// Effective property values: manifest defaults overlaid with the user's.
    public var effectivePropertyValues: [String: WEPropertyValue] {
        manifest.defaultPropertyValues.merging(propertyValues ?? [:]) { _, user in user }
    }
}
