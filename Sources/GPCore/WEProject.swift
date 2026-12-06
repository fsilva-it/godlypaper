import Foundation

/// A user-property value flowing between UI, storage, and the web shim.
public enum WEPropertyValue: Codable, Sendable, Equatable {
    case bool(Bool)
    case number(Double)
    case string(String)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let b = try? container.decode(Bool.self) { self = .bool(b); return }
        if let n = try? container.decode(Double.self) { self = .number(n); return }
        if let s = try? container.decode(String.self) { self = .string(s); return }
        throw DecodingError.typeMismatch(
            WEPropertyValue.self,
            .init(codingPath: decoder.codingPath, debugDescription: "Unsupported property value")
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let b): try container.encode(b)
        case .number(let n): try container.encode(n)
        case .string(let s): try container.encode(s)
        }
    }

    /// JSON-serializable primitive (for the JS bridge).
    public var jsonObject: Any {
        switch self {
        case .bool(let b): b
        case .number(let n): n
        case .string(let s): s
        }
    }
}

/// One user property from a Wallpaper Engine `project.json`
/// (`general.properties.<key>`). Unknown fields are ignored; unknown types
/// are preserved with their raw type string so nothing is lost on re-encode.
public struct WEProperty: Codable, Sendable, Equatable {
    public var type: String            // color, slider, checkbox, combo, textinput, file, …
    public var text: String?           // display label
    public var value: WEPropertyValue?
    public var min: Double?
    public var max: Double?
    public var step: Double?
    public var options: [WEComboOption]?
    public var order: Int?

    public init(
        type: String,
        text: String? = nil,
        value: WEPropertyValue? = nil,
        min: Double? = nil,
        max: Double? = nil,
        step: Double? = nil,
        options: [WEComboOption]? = nil,
        order: Int? = nil
    ) {
        self.type = type
        self.text = text
        self.value = value
        self.min = min
        self.max = max
        self.step = step
        self.options = options
        self.order = order
    }
}

public struct WEComboOption: Codable, Sendable, Equatable {
    public var label: String
    public var value: WEPropertyValue

    public init(label: String, value: WEPropertyValue) {
        self.label = label
        self.value = value
    }
}

/// Minimal Wallpaper Engine `project.json` parser — the subset needed to run
/// and configure WE *web* (and video) wallpapers. Field names in the wild are
/// lowercase; numbers sometimes arrive as strings (handled by
/// `WEPropertyValue`).
public struct WEProject: Codable, Sendable, Equatable {
    public struct General: Codable, Sendable, Equatable {
        public var properties: [String: WEProperty]?
    }

    public var title: String?
    public var type: String?           // "web", "video", "scene", "application"
    public var file: String?           // entry file
    public var preview: String?
    public var general: General?
    public var tags: [String]?
    public var contentrating: String?
    public var workshopid: WEPropertyValue?  // number or string in the wild

    public static func parse(data: Data) throws -> WEProject {
        try JSONDecoder().decode(WEProject.self, from: data)
    }

    public static func parse(fileURL: URL) throws -> WEProject {
        try parse(data: Data(contentsOf: fileURL))
    }

    /// Current values for every property (defaults from the schema), in the
    /// `{key: value}` shape the shim's `applyUserProperties` expects to wrap.
    public var defaultPropertyValues: [String: WEPropertyValue] {
        (general?.properties ?? [:]).compactMapValues(\.value)
    }
}
