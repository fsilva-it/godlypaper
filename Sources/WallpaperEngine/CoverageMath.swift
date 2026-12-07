import CoreGraphics

/// Pure geometry for the occlusion detector: how much of `region` is covered
/// by the union of `rects`. Coordinate-compression sweep — O((2n)²) cells for
/// n rects, trivially fast for the handful of on-screen windows involved.
public enum CoverageMath {
    /// Returns coverage in `0...1`. An empty/degenerate region counts as
    /// fully covered (there is nothing left to show).
    public static func coverage(of rects: [CGRect], over region: CGRect) -> Double {
        guard region.width > 0, region.height > 0 else { return 1 }

        let clipped = rects
            .map { $0.intersection(region) }
            .filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
        guard !clipped.isEmpty else { return 0 }

        var xs: Set<CGFloat> = [region.minX, region.maxX]
        var ys: Set<CGFloat> = [region.minY, region.maxY]
        for rect in clipped {
            xs.insert(rect.minX); xs.insert(rect.maxX)
            ys.insert(rect.minY); ys.insert(rect.maxY)
        }
        let sortedX = xs.sorted()
        let sortedY = ys.sorted()

        var covered: Double = 0
        for xi in 0..<(sortedX.count - 1) {
            let x0 = sortedX[xi], x1 = sortedX[xi + 1]
            let midX = (x0 + x1) / 2
            for yi in 0..<(sortedY.count - 1) {
                let y0 = sortedY[yi], y1 = sortedY[yi + 1]
                let midY = (y0 + y1) / 2
                if clipped.contains(where: { $0.minX <= midX && midX < $0.maxX && $0.minY <= midY && midY < $0.maxY }) {
                    covered += Double((x1 - x0) * (y1 - y0))
                }
            }
        }
        return covered / Double(region.width * region.height)
    }
}
