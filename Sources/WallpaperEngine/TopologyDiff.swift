import CoreGraphics

/// Pure diff between two display topologies; drives `DesktopWindowManager`'s
/// reconcile. Kept free of AppKit so it is trivially unit-testable.
public struct TopologyDiff: Equatable, Sendable {
    public var added: [DisplaySnapshot]
    public var removed: [CGDirectDisplayID]
    /// Same display ID, different frame or scale — the window is reused and
    /// resized instead of torn down (avoids flicker).
    public var changed: [DisplaySnapshot]

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }

    public static func compute(
        old: [DisplaySnapshot],
        new: [DisplaySnapshot]
    ) -> TopologyDiff {
        let oldByID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let newByID = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var added: [DisplaySnapshot] = []
        var changed: [DisplaySnapshot] = []
        for snapshot in new {
            guard let previous = oldByID[snapshot.id] else {
                if !added.contains(where: { $0.id == snapshot.id }) { added.append(snapshot) }
                continue
            }
            if previous != snapshot, !changed.contains(where: { $0.id == snapshot.id }) {
                changed.append(snapshot)
            }
        }
        let removed = old.map(\.id).filter { newByID[$0] == nil }
        return TopologyDiff(added: added, removed: Array(Set(removed)).sorted(), changed: changed)
    }
}
