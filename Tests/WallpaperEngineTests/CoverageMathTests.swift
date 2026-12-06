import CoreGraphics
import Testing
@testable import WallpaperEngine

@Suite struct CoverageMathTests {
    let region = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test func noRectsIsZero() {
        #expect(CoverageMath.coverage(of: [], over: region) == 0)
    }

    @Test func fullCoverIsOne() {
        #expect(CoverageMath.coverage(of: [region], over: region) == 1)
    }

    @Test func oversizedCoverClampsToOne() {
        let huge = CGRect(x: -500, y: -500, width: 5000, height: 5000)
        #expect(CoverageMath.coverage(of: [huge], over: region) == 1)
    }

    @Test func halfCoverIsHalf() {
        let half = CGRect(x: 0, y: 0, width: 500, height: 800)
        #expect(abs(CoverageMath.coverage(of: [half], over: region) - 0.5) < 0.0001)
    }

    @Test func overlappingRectsAreNotDoubleCounted() {
        let a = CGRect(x: 0, y: 0, width: 600, height: 800)
        let b = CGRect(x: 400, y: 0, width: 600, height: 800)
        #expect(abs(CoverageMath.coverage(of: [a, b], over: region) - 1.0) < 0.0001)
    }

    @Test func disjointRectsSum() {
        let a = CGRect(x: 0, y: 0, width: 250, height: 800)
        let b = CGRect(x: 500, y: 0, width: 250, height: 800)
        #expect(abs(CoverageMath.coverage(of: [a, b], over: region) - 0.5) < 0.0001)
    }

    @Test func outOfBoundsRectIsIgnored() {
        let outside = CGRect(x: 2000, y: 2000, width: 300, height: 300)
        #expect(CoverageMath.coverage(of: [outside], over: region) == 0)
    }

    @Test func thresholdBoundaryBehaviour() {
        // 0.979 vs 0.981 around the detector's 0.98 threshold.
        let below = CGRect(x: 0, y: 0, width: 979, height: 800)
        let above = CGRect(x: 0, y: 0, width: 981, height: 800)
        #expect(CoverageMath.coverage(of: [below], over: region) < 0.98)
        #expect(CoverageMath.coverage(of: [above], over: region) > 0.98)
    }

    @Test func degenerateRegionCountsAsCovered() {
        #expect(CoverageMath.coverage(of: [], over: .zero) == 1)
    }

    @Test func manySmallTilesExactSum() {
        var tiles: [CGRect] = []
        for row in 0..<8 {
            for col in 0..<10 where (row + col).isMultiple(of: 2) {
                tiles.append(CGRect(x: CGFloat(col) * 100, y: CGFloat(row) * 100, width: 100, height: 100))
            }
        }
        #expect(abs(CoverageMath.coverage(of: tiles, over: region) - 0.5) < 0.0001)
    }
}
