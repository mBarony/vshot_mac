import Foundation

// MARK: - Alignment Guides & Edge Snapping

public struct GuideLine: Equatable, Sendable {
    public let isVertical: Bool
    public let position: Int
    public let start: Int
    public let end: Int

    public init(isVertical: Bool, position: Int, start: Int, end: Int) {
        self.isVertical = isVertical
        self.position = position
        self.start = start
        self.end = end
    }
}

public enum Guides {
    /// Returns `[start, center, end]` edge positions along one axis.
    public static func edges(start: Int, size: Int) -> (Int, Int, Int) {
        (start, start + size / 2, start + size)
    }

    /// Finds the smallest-magnitude offset `delta` (`|delta| <= reach`) aligning same-type edges (0↔0, 1↔1, 2↔2).
    public static func nearestOffset(start: Int, size: Int, others: [(Int, Int)], reach: Int) -> Int {
        guard reach >= 0, !others.isEmpty else { return 0 }
        let mine = edges(start: start, size: size)
        let myArr = [mine.0, mine.1, mine.2]
        var best = 0
        var bestDist = reach + 1

        for (oStart, oSize) in others {
            let theirs = edges(start: oStart, size: oSize)
            let theirArr = [theirs.0, theirs.1, theirs.2]
            for k in 0..<3 {
                let d = theirArr[k] - myArr[k]
                let ad = abs(d)
                if ad <= reach && ad < bestDist {
                    bestDist = ad
                    best = d
                }
            }
        }
        return best
    }

    /// Snaps a moving rect by aligning left/center/right and top/middle/bottom independently.
    public static func snapped(area: VRect, others: [VRect], reach: Int) -> VRect {
        guard !others.isEmpty, reach >= 0 else { return area }
        let xs = others.map { ($0.x, $0.width) }
        let ys = others.map { ($0.y, $0.height) }
        let dx = nearestOffset(start: area.x, size: area.width, others: xs, reach: reach)
        let dy = nearestOffset(start: area.y, size: area.height, others: ys, reach: reach)
        return area.offset(dx: dx, dy: dy)
    }

    /// Snaps a single moving side (`moved`) while keeping `fixed` stationary.
    /// Aligns start↔start if `moved <= fixed` or end↔end if `moved > fixed`. Rejects crossing/collapsing onto `fixed`.
    public static func snappedSide(fixed: Int, moved: Int, others: [(Int, Int)], reach: Int) -> Int {
        guard !others.isEmpty, reach >= 0 else { return moved }
        let isEnd = moved > fixed
        let origSign = moved > fixed ? 1 : (moved < fixed ? -1 : 0)
        var best = moved
        var bestDist = reach + 1

        for (oStart, oSize) in others {
            let candidate = isEnd ? (oStart + oSize) : oStart
            let d = candidate - moved
            let ad = abs(d)
            if ad <= reach && ad < bestDist {
                if origSign != 0 {
                    let newSign = candidate > fixed ? 1 : (candidate < fixed ? -1 : 0)
                    if newSign != origSign { continue }
                }
                bestDist = ad
                best = candidate
            }
        }
        return best
    }

    /// Snaps the dragged corner/edge(s) during handle stretch.
    public static func snappedStretch(original: VRect, grab: Grab, dx: Int, dy: Int, others: [VRect], reach: Int) -> SelectionMath.StretchResult {
        guard !others.isEmpty, reach >= 0 else {
            return SelectionMath.stretched(area: original, grab: grab, dx: dx, dy: dy)
        }
        let xs = others.map { ($0.x, $0.width) }
        let ys = others.map { ($0.y, $0.height) }

        var l = original.x
        var t = original.y
        var r = original.right
        var b = original.bottom

        switch grab {
        case .topLeft:
            l = snappedSide(fixed: r, moved: l + dx, others: xs, reach: reach)
            t = snappedSide(fixed: b, moved: t + dy, others: ys, reach: reach)
        case .top:
            t = snappedSide(fixed: b, moved: t + dy, others: ys, reach: reach)
        case .topRight:
            r = snappedSide(fixed: l, moved: r + dx, others: xs, reach: reach)
            t = snappedSide(fixed: b, moved: t + dy, others: ys, reach: reach)
        case .right:
            r = snappedSide(fixed: l, moved: r + dx, others: xs, reach: reach)
        case .bottomRight:
            r = snappedSide(fixed: l, moved: r + dx, others: xs, reach: reach)
            b = snappedSide(fixed: t, moved: b + dy, others: ys, reach: reach)
        case .bottom:
            b = snappedSide(fixed: t, moved: b + dy, others: ys, reach: reach)
        case .bottomLeft:
            l = snappedSide(fixed: r, moved: l + dx, others: xs, reach: reach)
            b = snappedSide(fixed: t, moved: b + dy, others: ys, reach: reach)
        case .left:
            l = snappedSide(fixed: r, moved: l + dx, others: xs, reach: reach)
        default:
            return SelectionMath.stretched(area: original, grab: grab, dx: dx, dy: dy)
        }

        let crossedX = (grab == .left || grab == .topLeft || grab == .bottomLeft)
            ? (l > original.right)
            : ((grab == .right || grab == .topRight || grab == .bottomRight) ? (r < original.x) : false)
        let crossedY = (grab == .top || grab == .topLeft || grab == .topRight)
            ? (t > original.bottom)
            : ((grab == .bottom || grab == .bottomLeft || grab == .bottomRight) ? (b < original.y) : false)

        let rect = VRect(x: min(l, r), y: min(t, b), width: abs(r - l), height: abs(b - t))
        return SelectionMath.StretchResult(rect: rect, crossedX: crossedX, crossedY: crossedY)
    }

    /// Snaps a dragged line/arrow/ruler endpoint relative to the fixed endpoint.
    public static func snappedEndpoint(fixed: VPoint, moved: VPoint, others: [VRect], reach: Int) -> VPoint {
        guard !others.isEmpty, reach >= 0 else { return moved }
        let xs = others.map { ($0.x, $0.width) }
        let ys = others.map { ($0.y, $0.height) }
        let nx = snappedSide(fixed: fixed.x, moved: moved.x, others: xs, reach: reach)
        let ny = snappedSide(fixed: fixed.y, moved: moved.y, others: ys, reach: reach)
        return VPoint(x: nx, y: ny)
    }

    /// Snaps a newly dragged box (both dragged edges relative to origin, and origin edges if aligned).
    public static func snappedBox(origin: VPoint, cursor: VPoint, others: [VRect], reach: Int) -> (VPoint, VPoint) {
        guard !others.isEmpty, reach >= 0 else { return (origin, cursor) }
        let xs = others.map { ($0.x, $0.width) }
        let ys = others.map { ($0.y, $0.height) }
        let ox = snappedSide(fixed: cursor.x, moved: origin.x, others: xs, reach: reach)
        let oy = snappedSide(fixed: cursor.y, moved: origin.y, others: ys, reach: reach)
        let cx = snappedSide(fixed: ox, moved: cursor.x, others: xs, reach: reach)
        let cy = snappedSide(fixed: oy, moved: cursor.y, others: ys, reach: reach)
        return (VPoint(x: ox, y: oy), VPoint(x: cx, y: cy))
    }

    /// Snaps a counter disk center using its full disk box.
    public static func snappedCenter(center: VPoint, thickness: Int, others: [VRect], reach: Int) -> VPoint {
        let box = SelectionMath.counterBox(center: center, thickness: thickness)
        let moved = snapped(area: box, others: others, reach: reach)
        return VPoint(x: center.x + (moved.x - box.x), y: center.y + (moved.y - box.y))
    }

    /// Collects visible non-backdrop shape areas as snap targets.
    public static func targets(in scene: Scene, enabled: Bool) -> [VRect] {
        guard enabled else { return [] }
        return scene.shapes.compactMap { s in
            guard s.tool != .backdrop, s.area.touches(scene.crop) else { return nil }
            return s.area
        }
    }

    /// Computes exact dashed guide lines (in capture coordinates) where `area` matches any target edge.
    public static func lines(for area: VRect, others: [VRect]) -> [GuideLine] {
        guard !others.isEmpty else { return [] }
        let mx = edges(start: area.x, size: area.width)
        let my = edges(start: area.y, size: area.height)
        let mxArr = [mx.0, mx.1, mx.2]
        let myArr = [my.0, my.1, my.2]

        var result: [GuideLine] = []
        for other in others {
            let ox = edges(start: other.x, size: other.width)
            let oy = edges(start: other.y, size: other.height)
            let oxArr = [ox.0, ox.1, ox.2]
            let oyArr = [oy.0, oy.1, oy.2]

            for k in 0..<3 {
                if mxArr[k] == oxArr[k] {
                    result.append(GuideLine(
                        isVertical: true,
                        position: mxArr[k],
                        start: min(area.y, other.y),
                        end: max(area.bottom, other.bottom)
                    ))
                }
                if myArr[k] == oyArr[k] {
                    result.append(GuideLine(
                        isVertical: false,
                        position: myArr[k],
                        start: min(area.x, other.x),
                        end: max(area.right, other.right)
                    ))
                }
            }
        }
        return result
    }
}
