import Foundation
import GPCore

/// One gallery listing. URLs are absolute (the index indirects every asset,
/// so packages can migrate hosts with a CI-only change).
public struct GalleryEntry: Codable, Sendable, Identifiable, Equatable {
    public struct PackageRef: Codable, Sendable, Equatable {
        public var url: String
        public var sha256: String
        public var size: Int64

        public init(url: String, sha256: String, size: Int64) {
            self.url = url
            self.sha256 = sha256
            self.size = size
        }
    }

    public var slug: String
    public var version: String
    public var type: WallpaperType
    public var title: String
    public var author: String?
    public var license: String
    public var preview: String
    public var package: PackageRef
    public var tags: [String]?
    public var contentRating: String?
    public var minAppVersion: String?
    public var downloads: Int?
    public var publishedAt: String?

    public var id: String { slug }

    public init(
        slug: String,
        version: String,
        type: WallpaperType,
        title: String,
        author: String? = nil,
        license: String,
        preview: String,
        package: PackageRef,
        tags: [String]? = nil,
        contentRating: String? = nil,
        minAppVersion: String? = nil,
        downloads: Int? = nil,
        publishedAt: String? = nil
    ) {
        self.slug = slug
        self.version = version
        self.type = type
        self.title = title
        self.author = author
        self.license = license
        self.preview = preview
        self.package = package
        self.tags = tags
        self.contentRating = contentRating
        self.minAppVersion = minAppVersion
        self.downloads = downloads
        self.publishedAt = publishedAt
    }
}

public struct GalleryIndex: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var generatedAt: String?
    /// Tombstones: clients purge cached listings for these slugs (installed
    /// local copies are untouched).
    public var removed: [String]?
    public var entries: [GalleryEntry]

    public init(schemaVersion: Int = 1, generatedAt: String? = nil, removed: [String]? = nil, entries: [GalleryEntry]) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.removed = removed
        self.entries = entries
    }
}
