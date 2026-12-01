import Foundation

// MARK: - Ruler Geometry & Automatic Color-Run Keyboard Probe

public enum RulerMath {
    public static func length(of area: VRect) -> Int {
        Int(hypot(Double(area.width), Double(area.height)).rounded())
    }

    public static func sameColor(_ a: VColor, _ b: VColor, tolerance: Int = EditorConstants.rulerTolerance) -> Bool {
        abs(Int(a.r) - Int(b.r)) <= tolerance &&
        abs(Int(a.g) - Int(b.g)) <= tolerance &&
        abs(Int(a.b) - Int(b.b)) <= tolerance
    }

    /// Scans a horizontal or vertical color run in `surface` starting at `(x, y)`.
    /// Returns the measured rect in surface pixel coordinates, or nil if out of bounds.
    public static func measureRun(in surface: PixelSurface, at x: Int, _ y: Int, probe: Probe) -> VRect? {
        guard probe != .none, let seed = surface.pixel(at: x, y) else { return nil }

        switch probe {
        case .horizontal, .left, .right:
            var start = x
            if probe == .horizontal || probe == .left {
                while start > 0, let px = surface.pixel(at: start - 1, y), sameColor(px, seed) {
                    start -= 1
                }
            }
            var end = x + 1
            if probe == .horizontal || probe == .right {
                while end < surface.width, let px = surface.pixel(at: end, y), sameColor(px, seed) {
                    end += 1
                }
            }
            let rStart = (probe == .right) ? x : start
            let rEnd = (probe == .left) ? x : end
            let width = max(0, rEnd - rStart)
            return VRect(x: rStart, y: y, width: width, height: 0)

        case .vertical, .up, .down:
            var start = y
            if probe == .vertical || probe == .up {
                while start > 0, let px = surface.pixel(at: x, start - 1), sameColor(px, seed) {
                    start -= 1
                }
            }
            var end = y + 1
            if probe == .vertical || probe == .down {
                while end < surface.height, let px = surface.pixel(at: x, end), sameColor(px, seed) {
                    end += 1
                }
            }
            let rStart = (probe == .down) ? y : start
            let rEnd = (probe == .up) ? y : end
            let height = max(0, rEnd - rStart)
            return VRect(x: x, y: rStart, width: 0, height: height)

        case .none:
            return nil
        }
    }

    /// Computes ruler pill label box centered at midpoint, flipping if near image bounds and clamping inside `bounds`.
    public static func labelBox(
        from: VPoint,
        to: VPoint,
        area: VRect,
        pillWidth: Int,
        pillHeight: Int,
        gap: Int,
        bounds: VRect
    ) -> VRect {
        let midX = (from.x + to.x) / 2
        let midY = (from.y + to.y) / 2
        let lying = area.width >= area.height

        var lx: Int
        var ly: Int
        if lying {
            lx = midX - pillWidth / 2
            ly = midY - gap - pillHeight
            if ly < bounds.y {
                ly = midY + gap
            }
        } else {
            lx = midX + gap
            ly = midY - pillHeight / 2
            if lx + pillWidth > bounds.right {
                lx = midX - gap - pillWidth
            }
        }

        if bounds.width > 0 && bounds.height > 0 {
            let maxX = max(bounds.x, bounds.right - pillWidth)
            let maxY = max(bounds.y, bounds.bottom - pillHeight)
            lx = min(max(lx, bounds.x), maxX)
            ly = min(max(ly, bounds.y), maxY)
        }
        return VRect(x: lx, y: ly, width: pillWidth, height: pillHeight)
    }
}
