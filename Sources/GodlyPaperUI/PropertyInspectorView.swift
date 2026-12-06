import AppKit
import GPCore
import SwiftUI

/// Renders a wallpaper's user-property schema (WE-compatible) as live
/// controls. Edits apply immediately to running surfaces and persist to the
/// item.
struct PropertyInspectorView: View {
    @Environment(WallpaperCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    let item: WallpaperItem
    @State private var values: [String: WEPropertyValue] = [:]

    private var orderedProperties: [(key: String, property: GPProperty)] {
        (item.manifest.properties ?? [:])
            .map { (key: $0.key, property: $0.value) }
            .sorted {
                let a = $0.property.order ?? Int.max
                let b = $1.property.order ?? Int.max
                return a == b ? $0.key < $1.key : a < b
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                ForEach(orderedProperties, id: \.key) { entry in
                    control(key: entry.key, property: entry.property)
                }
            }
            .formStyle(.grouped)
            HStack {
                Button("Reset to Defaults") {
                    values = item.manifest.defaultPropertyValues
                    push()
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(minWidth: 420, minHeight: 320)
        .navigationTitle(item.title)
        .onAppear { values = item.effectivePropertyValues }
    }

    @ViewBuilder
    private func control(key: String, property: GPProperty) -> some View {
        let label = property.label ?? key
        switch property.type {
        case "slider":
            let range = (property.min ?? 0)...(max(property.max ?? 1, (property.min ?? 0) + 0.001))
            VStack(alignment: .leading) {
                Text("\(label): \(numberValue(key), format: .number.precision(.fractionLength(0...2)))\(property.suffix ?? "")")
                Slider(
                    value: numberBinding(key),
                    in: range,
                    step: property.step ?? ((range.upperBound - range.lowerBound) / 100)
                )
            }
        case "bool":
            Toggle(label, isOn: boolBinding(key))
        case "color":
            ColorPicker(label, selection: colorBinding(key))
        case "choice":
            Picker(label, selection: stringBinding(key)) {
                ForEach(property.options ?? [], id: \.label) { option in
                    Text(option.label).tag(stringValue(of: option.value))
                }
            }
        case "text":
            TextField(label, text: stringBinding(key))
        default:
            LabeledContent(label) {
                Text("Unsupported type: \(property.type)").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Value plumbing

    private func push() {
        coordinator.updateProperties(values, for: item)
    }

    private func numberValue(_ key: String) -> Double {
        if case .number(let n)? = values[key] { return n }
        if case .string(let s)? = values[key], let n = Double(s) { return n }
        return 0
    }

    private func numberBinding(_ key: String) -> Binding<Double> {
        Binding(
            get: { numberValue(key) },
            set: { values[key] = .number($0); push() }
        )
    }

    private func boolBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { if case .bool(let b)? = values[key] { b } else { false } },
            set: { values[key] = .bool($0); push() }
        )
    }

    private func stringValue(of value: WEPropertyValue) -> String {
        switch value {
        case .string(let s): s
        case .number(let n): String(n)
        case .bool(let b): String(b)
        }
    }

    private func stringBinding(_ key: String) -> Binding<String> {
        Binding(
            get: { values[key].map(stringValue(of:)) ?? "" },
            set: { values[key] = .string($0); push() }
        )
    }

    /// WE colors are "r g b" float strings; bridge to SwiftUI Color.
    private func colorBinding(_ key: String) -> Binding<Color> {
        Binding(
            get: {
                guard case .string(let s)? = values[key] else { return .white }
                let parts = s.split(separator: " ").compactMap { Double($0) }
                guard parts.count >= 3 else { return .white }
                return Color(red: parts[0], green: parts[1], blue: parts[2])
            },
            set: { color in
                let resolved = NSColor(color).usingColorSpace(.sRGB) ?? .white
                let formatted = [resolved.redComponent, resolved.greenComponent, resolved.blueComponent]
                    .map { String(format: "%.4g", $0) }
                    .joined(separator: " ")
                values[key] = .string(formatted)
                push()
            }
        )
    }
}
