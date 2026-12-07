import CoreGraphics
import Testing
@testable import WallpaperEngine

private func snapshot(
    id: CGDirectDisplayID,
    x: CGFloat = 0,
    width: CGFloat = 2560,
    height: CGFloat = 1600,
    scale: CGFloat = 2
) -> DisplaySnapshot {
    DisplaySnapshot(
        id: id,
        key: DisplayKey(rawValue: "uuid-\(id)"),
        frame: CGRect(x: x, y: 0, width: width, height: height),
        scale: scale
    )
}

@Suite struct TopologyDiffTests {
    @Test func emptyToEmptyIsEmpty() {
        let diff = TopologyDiff.compute(old: [], new: [])
        #expect(diff.isEmpty)
    }

    @Test func firstDisplayIsAdded() {
        let diff = TopologyDiff.compute(old: [], new: [snapshot(id: 1)])
        #expect(diff.added.map(\.id) == [1])
        #expect(diff.removed.isEmpty)
        #expect(diff.changed.isEmpty)
    }

    @Test func unpluggedDisplayIsRemoved() {
        let diff = TopologyDiff.compute(
            old: [snapshot(id: 1), snapshot(id: 2, x: 2560)],
            new: [snapshot(id: 1)]
        )
        #expect(diff.added.isEmpty)
        #expect(diff.removed == [2])
        #expect(diff.changed.isEmpty)
    }

    @Test func resolutionChangeIsChangedNotReadded() {
        let diff = TopologyDiff.compute(
            old: [snapshot(id: 1, width: 2560, height: 1600)],
            new: [snapshot(id: 1, width: 1920, height: 1200)]
        )
        #expect(diff.added.isEmpty)
        #expect(diff.removed.isEmpty)
        #expect(diff.changed.map(\.id) == [1])
    }

    @Test func scaleChangeIsChanged() {
        let diff = TopologyDiff.compute(
            old: [snapshot(id: 1, scale: 2)],
            new: [snapshot(id: 1, scale: 1)]
        )
        #expect(diff.changed.map(\.id) == [1])
    }

    @Test func identicalTopologyIsEmpty() {
        let displays = [snapshot(id: 1), snapshot(id: 2, x: 2560)]
        let diff = TopologyDiff.compute(old: displays, new: displays)
        #expect(diff.isEmpty)
    }

    @Test func simultaneousAddRemoveChange() {
        let diff = TopologyDiff.compute(
            old: [snapshot(id: 1), snapshot(id: 2, x: 2560)],
            new: [snapshot(id: 1, scale: 1), snapshot(id: 3, x: 2560)]
        )
        #expect(diff.added.map(\.id) == [3])
        #expect(diff.removed == [2])
        #expect(diff.changed.map(\.id) == [1])
    }

    @Test func duplicateDisplayIDsAreDeduplicated() {
        // Mirrored setups can report duplicate IDs; the diff must not emit
        // duplicate work items for them.
        let diff = TopologyDiff.compute(
            old: [],
            new: [snapshot(id: 1), snapshot(id: 1)]
        )
        #expect(diff.added.map(\.id) == [1])
    }
}
