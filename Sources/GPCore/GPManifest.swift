import Foundation

/// The `.godlypaper` package manifest, schema v1. Mirrors
/// `schemas/manifest.v1.schema.json` (the authoritative CC0 spec shared with
/// gallery CI). Unknown property-descriptor fields are preserved by the
/// forgiving decoders; unknown top-level fields are dropped on re-encode.
public struct GPManifest: Codable, Sendable, Equatable {
    public static let currentSchema = 1

    public struct Author: Codable, Sendable, Equatable {
        public var name: String
        public var url: String?
        public init(name: String, url: String? = nil) {
            self.name = name
            self.url = url
        }
    }

    public struct VideoOptions: Codable, Sendable, Equatable {
        public var muted: Bool?
        public var volume: Double?
        public var playbackRate: Double?
        public init(muted: Bool? = nil, volume: Double? = nil, playbackRate: Double? = nil) {
            self.muted = muted
            self.volume = volume
            self.playbackRate = playbackRate
        }
    }

    public struct WebOptions: Codable, Sendable, Equatable {
        public var allowNetwork: Bool?
        public init(allowNetwork: Bool? = nil) {
            self.allowNetwork = allowNetwork
        }
    }

    public struct Source: Codable, Sendable, Equatable {
        public var kind: String?           // original | we-import | url
        public var workshopId: String?
        public var originalManifest: String?
        public var url: String?
        public init(kind: String? = nil, workshopId: String? = nil, originalManifest: String? = nil, url: String? = nil) {
            self.kind = kind
            self.workshopId = workshopId
            self.originalManifest = originalManifest
            self.url = url
        }
    }

    public var schema: Int
    public var id: String
    public var version: String?
    public var type: WallpaperType
    public var title: String
    public var author: Author?
    public var license: String?
    public var entry: String
    public var preview: String?
    public var previewAnimated: String?
    public var fit: FitMode?
    public var tags: [String]?
    public var contentRating: String?
    public var minAppVersion: String?
    public var video: VideoOptions?
    public var web: WebOptions?
    public var properties: [String: GPProperty]?
    public var source: Source?

    public init(
        schema: Int = GPManifest.currentSchema,
        id: String,
        version: String? = nil,
        type: WallpaperType,
        title: String,
        author: Author? = nil,
        license: String? = nil,
        entry: String,
        preview: String? = nil,
        previewAnimated: String? = nil,
        fit: FitMode? = nil,
        tags: [String]? = nil,
        contentRating: String? = nil,
        minAppVersion: String? = nil,
        video: VideoOptions? = nil,
        web: WebOptions? = nil,
        properties: [String: GPProperty]? = nil,
        source: Source? = nil
    ) {
        self.schema = schema
        self.id = id
        self.version = version
        self.type = type
        self.title = title
        self.author = author
        self.license = license
        self.entry = entry
        self.preview = preview
        self.previewAnimated = previewAnimated
        self.fit = fit
        self.tags = tags
        self.contentRating = contentRating
        self.minAppVersion = minAppVersion
        self.video = video
        self.web = web
        self.properties = properties
        self.source = source
    }

    // MARK: - Validation

    public enum ValidationError: Error, Equatable {
        case unsupportedSchema(Int)
        case invalidID(String)
        case unsafePath(String)
    }

    /// Structural checks the JSON Schema also enforces; the app runs them on
    /// every import (packages arrive from untrusted places).
    public func validate() throws {
        guard schema <= Self.currentSchema else {
            throw ValidationError.unsupportedSchema(schema)
        }
        guard id.range(of: "^[a-z0-9][a-z0-9-]{2,63}$", options: .regularExpression) != nil else {
            throw ValidationError.invalidID(id)
        }
        for path in [entry, preview, previewAnimated].compactMap({ $0 }) {
            guard !path.hasPrefix("/"), !path.contains("..") else {
                throw ValidationError.unsafePath(path)
            }
        }
    }

    public static func parse(data: Data) throws -> GPManifest {
        let manifest = try JSONDecoder().decode(GPManifest.self, from: data)
        try manifest.validate()
        return manifest
    }

    public static func parse(fileURL: URL) throws -> GPManifest {
        try parse(data: Data(contentsOf: fileURL))
    }

    /// Property defaults in the shape the web shim delivers.
    public var defaultPropertyValues: [String: WEPropertyValue] {
        (properties ?? [:]).compactMapValues(\.default)
    }
}

/// A user-property descriptor (WE-compatible so WE wallpapers import
/// losslessly — see docs/spec/package-format-v1.md for the mapping table).
public struct GPProperty: Codable, Sendable, Equatable {
    public var type: String            // color, slider, bool, choice, text, file
    public var label: String?
    public var order: Int?
    public var `default`: WEPropertyValue?
    public var min: Double?
    public var max: Double?
    public var step: Double?
    public var suffix: String?
    public var maxLength: Int?
    public var fileType: String?
    public var options: [GPChoiceOption]?

    public init(
        type: String,
        label: String? = nil,
        order: Int? = nil,
        default: WEPropertyValue? = nil,
        min: Double? = nil,
        max: Double? = nil,
        step: Double? = nil,
        suffix: String? = nil,
        maxLength: Int? = nil,
        fileType: String? = nil,
        options: [GPChoiceOption]? = nil
    ) {
        self.type = type
        self.label = label
        self.order = order
        self.default = `default`
        self.min = min
        self.max = max
        self.step = step
        self.suffix = suffix
        self.maxLength = maxLength
        self.fileType = fileType
        self.options = options
    }
}

public struct GPChoiceOption: Codable, Sendable, Equatable {
    public var label: String
    public var value: WEPropertyValue

    public init(label: String, value: WEPropertyValue) {
        self.label = label
        self.value = value
    }
}

// MARK: - Wallpaper Engine conversion

extension GPManifest {
    /// Lossless-as-possible conversion from a WE `project.json` (web or video
    /// wallpapers; scenes are rejected upstream).
    public static func fromWEProject(
        _ project: WEProject,
        id: String,
        fallbackEntry: String
    ) -> GPManifest {
        let type: WallpaperType = (project.type?.lowercased() == "video") ? .video : .web
        var properties: [String: GPProperty] = [:]
        for (key, weProperty) in project.general?.properties ?? [:] {
            properties[key] = GPProperty(fromWE: weProperty)
        }
        let workshopId: String? = switch project.workshopid {
        case .string(let s): s
        case .number(let n): String(Int(n))
        case .bool, nil: nil
        }
        return GPManifest(
            id: id,
            type: type,
            title: project.title ?? id,
            entry: project.file ?? fallbackEntry,
            preview: project.preview,
            tags: project.tags,
            contentRating: project.contentrating?.lowercased(),
            properties: properties.isEmpty ? nil : properties,
            source: Source(kind: "we-import", workshopId: workshopId, originalManifest: "project.json")
        )
    }
}

extension GPProperty {
    /// WE type names → GP type names (unknown types kept verbatim so nothing
    /// is lost; the UI skips descriptors it doesn't understand).
    public init(fromWE we: WEProperty) {
        let typeMap: [String: String] = [
            "color": "color",
            "slider": "slider",
            "checkbox": "bool",
            "bool": "bool",
            "combo": "choice",
            "textinput": "text",
            "text": "text",
            "file": "file",
            "texture": "file",
        ]
        self.init(
            type: typeMap[we.type.lowercased()] ?? we.type,
            label: we.text,
            order: we.order,
            default: we.value,
            min: we.min,
            max: we.max,
            step: we.step,
            options: we.options?.map { GPChoiceOption(label: $0.label, value: $0.value) }
        )
    }
}
