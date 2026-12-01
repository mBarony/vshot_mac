import Foundation

// MARK: - Selection, Handles, Hit-Testing & Geometry Helpers

public enum SelectionMath {
    // MARK: Counter geometry

    public static func counterRadius(thickness: Double) -> Double {
        thickness * 4.0
    }

    public static func counterBox(center: VPoint, thickness: Int) -> VRect {
        let r = Int(counterRadius(thickness: Double(thickness)))
        return VRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
    }

    public static func tipAngle(of mark: Shape) -> Double {
        guard mark.points.count >= 2 else { return .pi / 4.0 }
        let p0 = mark.points[0]
        let p1 = mark.points[1]
        if p1 == p0 { return .pi / 4.0 }
        return atan2(Double(p1.y - p0.y), Double(p1.x - p0.x))
    }

    public static func tipHandlePoint(center: VPoint, radius: Double, angle: Double) -> VPoint {
        let dist = radius * EditorConstants.tipHandleReach
        return VPoint(
            x: Int((Double(center.x) + cos(angle) * dist).rounded()),
            y: Int((Double(center.y) + sin(angle) * dist).rounded())
        )
    }

    // MARK: Shift constraints

    public static func snapToAngle(origin: VPoint, cursor: VPoint) -> VPoint {
        let dx = cursor.x - origin.x
        let dy = cursor.y - origin.y
        let across = abs(dx)
        let down = abs(dy)
        if down * 1000 < across * 414 {
            return VPoint(x: cursor.x, y: origin.y)
        }
        if across * 1000 < down * 414 {
            return VPoint(x: origin.x, y: cursor.y)
        }
        let reach = (across + down) / 2
        let sx = dx < 0 ? -reach : reach
        let sy = dy < 0 ? -reach : reach
        return VPoint(x: origin.x + sx, y: origin.y + sy)
    }

    public static func snapToSquare(origin: VPoint, cursor: VPoint) -> VPoint {
        let side = max(abs(cursor.x - origin.x), abs(cursor.y - origin.y))
        let sx = cursor.x < origin.x ? -side : side
        let sy = cursor.y < origin.y ? -side : side
        return VPoint(x: origin.x + sx, y: origin.y + sy)
    }

    public static func shiftSnap(tool: Tool, origin: VPoint, cursor: VPoint) -> VPoint {
        if tool.isDiagonalTool {
            return snapToAngle(origin: origin, cursor: cursor)
        }
        if tool == .rectangle || tool == .oval {
            return snapToSquare(origin: origin, cursor: cursor)
        }
        return cursor
    }

    // MARK: Usability & Remapping

    public static func isUsable(_ area: VRect, tool: Tool) -> Bool {
        if tool.isStrokeTool || tool.isClickTool { return true }
        if tool.isDiagonalTool { return area.width >= 1 || area.height >= 1 }
        return area.width >= 1 && area.height >= 1
    }

    public static func isPreviewable(_ area: VRect, tool: Tool) -> Bool {
        if tool.isDiagonalTool { return area.width > 0 || area.height > 0 }
        return area.width > 0 && area.height > 0
    }

    public static func remap(_ p: VPoint, from: VRect, to: VRect) -> VPoint {
        let nx = from.width == 0 ? to.x : to.x + (p.x - from.x) * to.width / from.width
        let ny = from.height == 0 ? to.y : to.y + (p.y - from.y) * to.height / from.height
        return VPoint(x: nx, y: ny)
    }

    // MARK: Handles

    public static func handleRect(at center: VPoint) -> VRect {
        let half = EditorConstants.handleSize / 2
        return VRect(x: center.x - half, y: center.y - half, width: EditorConstants.handleSize, height: EditorConstants.handleSize)
    }

    public static func handleRect(of area: VRect, grab: Grab) -> VRect {
        let c: VPoint
        switch grab {
        case .topLeft:     c = VPoint(area.x, area.y)
        case .top:         c = VPoint(area.midX, area.y)
        case .topRight:    c = VPoint(area.right, area.y)
        case .right:       c = VPoint(area.right, area.midY)
        case .bottomRight: c = VPoint(area.right, area.bottom)
        case .bottom:      c = VPoint(area.midX, area.bottom)
        case .bottomLeft:  c = VPoint(area.x, area.bottom)
        case .left:        c = VPoint(area.x, area.midY)
        default:           return VRect()
        }
        return handleRect(at: c)
    }

    // MARK: Distance & Hit-Testing (Client Coordinates)

    public static func nearSegment(_ p: VPoint, from a: VPoint, to b: VPoint, reach: Int = EditorConstants.lineReach) -> Bool {
        let dx = Double(b.x - a.x)
        let dy = Double(b.y - a.y)
        let len2 = dx * dx + dy * dy
        let t: Double
        if len2 == 0 {
            t = 0
        } else {
            let proj = (Double(p.x - a.x) * dx + Double(p.y - a.y) * dy) / len2
            t = max(0.0, min(1.0, proj))
        }
        let cx = Double(a.x) + t * dx
        let cy = Double(a.y) + t * dy
        let ex = Double(p.x) - cx
        let ey = Double(p.y) - cy
        return (ex * ex + ey * ey) <= Double(reach * reach)
    }

    public static func nearStroke(_ p: VPoint, points: [VPoint], reach: Int = EditorConstants.lineReach) -> Bool {
        guard !points.isEmpty else { return false }
        if points.count == 1 {
            let dx = Double(p.x - points[0].x)
            let dy = Double(p.y - points[0].y)
            return dx * dx + dy * dy <= Double(reach * reach)
        }
        for i in 1..<points.count {
            if nearSegment(p, from: points[i - 1], to: points[i], reach: reach) {
                return true
            }
        }
        return false
    }

    public static func nearCounter(_ p: VPoint, box: VRect) -> Bool {
        let cx = Double(box.x) + Double(box.width) / 2.0
        let cy = Double(box.y) + Double(box.height) / 2.0
        let r = Double(max(box.width, box.height)) / 2.0
        let dx = Double(p.x) - cx
        let dy = Double(p.y) - cy
        return (dx * dx + dy * dy) <= (r * r)
    }

    public struct HitPart: Equatable, Sendable {
        public let grab: Grab
        public let isLens: Bool
        public init(_ grab: Grab, isLens: Bool = false) {
            self.grab = grab
            self.isLens = isLens
        }
    }

    /// Tests hit against handles + body of a single shape (already converted to client coords).
    public static func partAt(
        _ p: VPoint,
        shape: Shape,
        clientArea: VRect,
        clientLens: VRect? = nil,
        clientStroke: [VPoint] = [],
        viewScale: Double = 1.0
    ) -> HitPart {
        if shape.tool == .backdrop { return HitPart(.none) }

        if shape.tool.isDiagonalTool {
            let dummy = Shape(tool: shape.tool, area: clientArea, origin: shape.origin)
            let (from, to) = dummy.lineEnds()
            if handleRect(at: from).grown(by: EditorConstants.handleReach).contains(p) {
                return HitPart(.lineStart)
            }
            if handleRect(at: to).grown(by: EditorConstants.handleReach).contains(p) {
                return HitPart(.lineEnd)
            }
            if nearSegment(p, from: from, to: to) {
                return HitPart(.body)
            }
            return HitPart(.none)
        }

        if shape.tool == .counter {
            if shape.style.tip != .none {
                let r = counterRadius(thickness: Double(shape.thickness) * viewScale)
                let tipPos = tipHandlePoint(center: clientArea.center, radius: r, angle: tipAngle(of: shape))
                if handleRect(at: tipPos).grown(by: EditorConstants.handleReach).contains(p) {
                    return HitPart(.tip)
                }
            }
            if nearCounter(p, box: clientArea) {
                return HitPart(.body)
            }
            return HitPart(.none)
        }

        if shape.tool == .magnifier {
            for h in Grab.boxHandles {
                if handleRect(of: clientArea, grab: h).grown(by: EditorConstants.handleReach).contains(p) {
                    return HitPart(h, isLens: false)
                }
            }
            if let lens = clientLens {
                for h in Grab.boxHandles {
                    if handleRect(of: lens, grab: h).grown(by: EditorConstants.handleReach).contains(p) {
                        return HitPart(h, isLens: true)
                    }
                }
                if lens.contains(p) {
                    return HitPart(.body, isLens: true)
                }
            }
            if clientArea.contains(p) {
                return HitPart(.body, isLens: false)
            }
            return HitPart(.none)
        }

        // Box handles (rectangle, oval, text, blur, freehand, highlighter)
        for h in Grab.boxHandles {
            if handleRect(of: clientArea, grab: h).grown(by: EditorConstants.handleReach).contains(p) {
                return HitPart(h)
            }
        }

        if shape.tool.isStrokeTool {
            if nearStroke(p, points: clientStroke) {
                return HitPart(.body)
            }
            return HitPart(.none)
        }

        if clientArea.contains(p) {
            return HitPart(.body)
        }
        return HitPart(.none)
    }

    /// Body-only hit test (used for selecting non-selected shapes).
    public static func hitsBody(
        _ p: VPoint,
        shape: Shape,
        clientArea: VRect,
        clientLens: VRect? = nil,
        clientStroke: [VPoint] = []
    ) -> Bool {
        if shape.tool == .backdrop { return false }
        if shape.tool.isDiagonalTool {
            let dummy = Shape(tool: shape.tool, area: clientArea, origin: shape.origin)
            let (from, to) = dummy.lineEnds()
            return nearSegment(p, from: from, to: to)
        }
        if shape.tool == .counter {
            return nearCounter(p, box: clientArea)
        }
        if shape.tool == .magnifier {
            if let lens = clientLens, lens.contains(p) { return true }
            return clientArea.contains(p)
        }
        if shape.tool.isStrokeTool {
            return nearStroke(p, points: clientStroke)
        }
        return clientArea.contains(p)
    }

    // MARK: Stretching, Flipping & Endpoint Movement

    public struct StretchResult: Equatable, Sendable {
        public let rect: VRect
        public let crossedX: Bool
        public let crossedY: Bool
    }

    public static func stretched(area: VRect, grab: Grab, dx: Int, dy: Int) -> StretchResult {
        var l = area.x
        var t = area.y
        var r = area.right
        var b = area.bottom

        var crossedX = false
        var crossedY = false

        switch grab {
        case .body:
            return StretchResult(rect: area.offset(dx: dx, dy: dy), crossedX: false, crossedY: false)
        case .topLeft:
            l += dx; t += dy
            crossedX = dx > area.width
            crossedY = dy > area.height
        case .top:
            t += dy
            crossedY = dy > area.height
        case .topRight:
            r += dx; t += dy
            crossedX = -dx > area.width
            crossedY = dy > area.height
        case .right:
            r += dx
            crossedX = -dx > area.width
        case .bottomRight:
            r += dx; b += dy
            crossedX = -dx > area.width
            crossedY = -dy > area.height
        case .bottom:
            b += dy
            crossedY = -dy > area.height
        case .bottomLeft:
            l += dx; b += dy
            crossedX = dx > area.width
            crossedY = -dy > area.height
        case .left:
            l += dx
            crossedX = dx > area.width
        default:
            break
        }

        let rect = VRect(
            x: min(l, r),
            y: min(t, b),
            width: abs(r - l),
            height: abs(b - t)
        )
        return StretchResult(rect: rect, crossedX: crossedX, crossedY: crossedY)
    }

    /// Moves one endpoint of a diagonal shape (line/arrow/ruler), keeping the other fixed and updating origin corner.
    public static func movedEndpoint(shape: Shape, grab: Grab, dx: Int, dy: Int) -> Shape {
        let (origFrom, origTo) = shape.lineEnds()
        var from = origFrom
        var to = origTo
        if grab == .lineStart {
            from = VPoint(origFrom.x + dx, origFrom.y + dy)
        } else if grab == .lineEnd {
            to = VPoint(origTo.x + dx, origTo.y + dy)
        }
        var copy = shape
        copy.area = VRect.from(p1: from, p2: to)
        copy.origin = Corner.from(origin: from, cursor: to)
        return copy
    }
}
