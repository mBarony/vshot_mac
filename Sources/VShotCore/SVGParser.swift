import Foundation
import CoreGraphics

// MARK: - Lightweight Subset SVG Parser & CoreGraphics Renderer

public struct SVGShapeItem: @unchecked Sendable {
    public let path: CGPath
    public let strokeWidth: CGFloat
    public let hasStroke: Bool
    public let hasFill: Bool
    public let fillOpacity: CGFloat
}

public struct SVGIcon: Sendable {
    public let width: CGFloat
    public let height: CGFloat
    public let items: [SVGShapeItem]

    public func draw(in ctx: CGContext, at origin: CGPoint, size: CGFloat, color: VColor) {
        ctx.saveGState()
        let scale = size / max(width, 1)
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: scale, y: scale)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        for item in items {
            if item.hasFill {
                ctx.setFillColor(color.cgColor(alpha: item.fillOpacity))
                ctx.addPath(item.path)
                ctx.fillPath()
            }
            if item.hasStroke {
                ctx.setStrokeColor(color.cgColor())
                ctx.setLineWidth(item.strokeWidth)
                ctx.addPath(item.path)
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
    }
}

public enum SVGParser {
    public static func parse(_ svg: String) -> SVGIcon {
        var rootWidth: CGFloat = 24
        var rootHeight: CGFloat = 24
        var rootStrokeWidth: CGFloat = 1.5
        var items: [SVGShapeItem] = []

        var idx = svg.startIndex
        while idx < svg.endIndex {
            guard let lt = svg[idx...].firstIndex(of: "<") else { break }
            guard let gt = svg[lt...].firstIndex(of: ">") else { break }
            let tagContent = String(svg[svg.index(after: lt)..<gt]).trimmingCharacters(in: .whitespacesAndNewlines)
            idx = svg.index(after: gt)

            if tagContent.isEmpty || tagContent.hasPrefix("/") || tagContent.hasPrefix("!") || tagContent.hasPrefix("?") {
                continue
            }

            let tagName = firstWord(of: tagContent)
            switch tagName {
            case "svg":
                if let w = attrDouble(tagContent, name: "width") { rootWidth = CGFloat(w) }
                if let h = attrDouble(tagContent, name: "height") { rootHeight = CGFloat(h) }
                if let sw = attrDouble(tagContent, name: "stroke-width") { rootStrokeWidth = CGFloat(sw) }
            case "rect":
                let x = CGFloat(attrDouble(tagContent, name: "x") ?? 0)
                let y = CGFloat(attrDouble(tagContent, name: "y") ?? 0)
                let w = CGFloat(attrDouble(tagContent, name: "width") ?? 0)
                let h = CGFloat(attrDouble(tagContent, name: "height") ?? 0)
                let rx = CGFloat(attrDouble(tagContent, name: "rx") ?? 0)
                let rect = CGRect(x: x, y: y, width: w, height: h)
                let path: CGPath
                if rx > 0 {
                    let r = min(rx, min(w, h) / 2)
                    path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
                } else {
                    path = CGPath(rect: rect, transform: nil)
                }
                items.append(makeItem(path: path, tag: tagContent, defaultStrokeWidth: rootStrokeWidth))
            case "circle":
                let cx = CGFloat(attrDouble(tagContent, name: "cx") ?? 0)
                let cy = CGFloat(attrDouble(tagContent, name: "cy") ?? 0)
                let r = CGFloat(attrDouble(tagContent, name: "r") ?? 0)
                let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                let path = CGPath(ellipseIn: rect, transform: nil)
                items.append(makeItem(path: path, tag: tagContent, defaultStrokeWidth: rootStrokeWidth))
            case "path":
                if let d = attrString(tagContent, name: "d") {
                    let path = parsePathData(d)
                    items.append(makeItem(path: path, tag: tagContent, defaultStrokeWidth: rootStrokeWidth))
                }
            default:
                break
            }
        }

        return SVGIcon(width: rootWidth, height: rootHeight, items: items)
    }

    private static func makeItem(path: CGPath, tag: String, defaultStrokeWidth: CGFloat) -> SVGShapeItem {
        let sw = CGFloat(attrDouble(tag, name: "stroke-width") ?? Double(defaultStrokeWidth))
        let fillAttr = attrString(tag, name: "fill") ?? "none"
        let strokeAttr = attrString(tag, name: "stroke") ?? "currentColor"
        let fillOp = CGFloat(attrDouble(tag, name: "fill-opacity") ?? 1.0)
        return SVGShapeItem(
            path: path,
            strokeWidth: sw,
            hasStroke: strokeAttr != "none",
            hasFill: fillAttr != "none",
            fillOpacity: fillOp
        )
    }

    private static func firstWord(of s: String) -> String {
        var end = s.startIndex
        while end < s.endIndex {
            let ch = s[end]
            if ch.isWhitespace || ch == "/" { break }
            end = s.index(after: end)
        }
        return String(s[..<end])
    }

    /// Whole-name attribute lookup so `stroke` never matches `stroke-width`.
    public static func attrString(_ tag: String, name: String) -> String? {
        let chars = Array(tag)
        let target = Array(name)
        var i = 0
        while i < chars.count {
            // Skip quoted values
            if chars[i] == "\"" || chars[i] == "'" {
                let q = chars[i]
                i += 1
                while i < chars.count && chars[i] != q { i += 1 }
                i += 1
                continue
            }
            if i + target.count < chars.count && chars[i..<(i + target.count)].elementsEqual(target) {
                let beforeOK = (i == 0) || chars[i - 1].isWhitespace
                var j = i + target.count
                while j < chars.count && chars[j].isWhitespace { j += 1 }
                if beforeOK && j < chars.count && chars[j] == "=" {
                    j += 1
                    while j < chars.count && chars[j].isWhitespace { j += 1 }
                    if j < chars.count && (chars[j] == "\"" || chars[j] == "'") {
                        let q = chars[j]
                        j += 1
                        let start = j
                        while j < chars.count && chars[j] != q { j += 1 }
                        return String(chars[start..<j])
                    }
                }
            }
            i += 1
        }
        return nil
    }

    public static func attrDouble(_ tag: String, name: String) -> Double? {
        guard let raw = attrString(tag, name: name) else { return nil }
        return Double(raw.trimmingCharacters(in: .whitespaces))
    }

    // MARK: - Path `d` Parser (M, L, H, V, C, A, Z — absolute & relative)

    public static func parsePathData(_ d: String) -> CGPath {
        let path = CGMutablePath()
        let chars = Array(d)
        var i = 0

        func skipSep() {
            while i < chars.count && (chars[i].isWhitespace || chars[i] == ",") { i += 1 }
        }

        func hasNumber() -> Bool {
            skipSep()
            guard i < chars.count else { return false }
            let c = chars[i]
            return c.isNumber || c == "-" || c == "+" || c == "."
        }

        func readNumber() -> Double {
            skipSep()
            let start = i
            if i < chars.count && (chars[i] == "-" || chars[i] == "+") { i += 1 }
            var seenDot = false
            while i < chars.count {
                let c = chars[i]
                if c.isNumber {
                    i += 1
                } else if c == "." && !seenDot {
                    seenDot = true
                    i += 1
                } else {
                    break
                }
            }
            if i < chars.count && (chars[i] == "e" || chars[i] == "E") {
                i += 1
                if i < chars.count && (chars[i] == "-" || chars[i] == "+") { i += 1 }
                while i < chars.count && chars[i].isNumber { i += 1 }
            }
            return Double(String(chars[start..<i])) ?? 0
        }

        func readFlag() -> Bool {
            skipSep()
            guard i < chars.count else { return false }
            let v = chars[i] == "1"
            i += 1
            return v
        }

        var cx = 0.0, cy = 0.0
        var sx = 0.0, sy = 0.0
        var cmd: Character = "\0"

        while i < chars.count {
            skipSep()
            guard i < chars.count else { break }

            if chars[i].isLetter {
                cmd = chars[i]
                i += 1
            } else if cmd == "\0" {
                break
            }

            switch cmd {
            case "M", "m":
                let rel = (cmd == "m")
                let x = readNumber() + (rel ? cx : 0)
                let y = readNumber() + (rel ? cy : 0)
                path.move(to: CGPoint(x: x, y: y))
                cx = x; cy = y; sx = x; sy = y
                cmd = rel ? "l" : "L"
            case "L", "l":
                let rel = (cmd == "l")
                let x = readNumber() + (rel ? cx : 0)
                let y = readNumber() + (rel ? cy : 0)
                path.addLine(to: CGPoint(x: x, y: y))
                cx = x; cy = y
            case "H", "h":
                let rel = (cmd == "h")
                let x = readNumber() + (rel ? cx : 0)
                path.addLine(to: CGPoint(x: x, y: cy))
                cx = x
            case "V", "v":
                let rel = (cmd == "v")
                let y = readNumber() + (rel ? cy : 0)
                path.addLine(to: CGPoint(x: cx, y: y))
                cy = y
            case "C", "c":
                let rel = (cmd == "c")
                let x1 = readNumber() + (rel ? cx : 0)
                let y1 = readNumber() + (rel ? cy : 0)
                let x2 = readNumber() + (rel ? cx : 0)
                let y2 = readNumber() + (rel ? cy : 0)
                let x  = readNumber() + (rel ? cx : 0)
                let y  = readNumber() + (rel ? cy : 0)
                path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
                cx = x; cy = y
            case "A", "a":
                let rel = (cmd == "a")
                let rx = readNumber()
                let ry = readNumber()
                let rot = readNumber()
                let largeArc = readFlag()
                let sweep = readFlag()
                let ex = readNumber() + (rel ? cx : 0)
                let ey = readNumber() + (rel ? cy : 0)
                for seg in arcToBeziers(x1: cx, y1: cy, rx: rx, ry: ry, rotationDeg: rot, largeArc: largeArc, sweep: sweep, x2: ex, y2: ey) {
                    path.addCurve(to: seg.end, control1: seg.c1, control2: seg.c2)
                }
                cx = ex; cy = ey
            case "Z", "z":
                path.closeSubpath()
                cx = sx; cy = sy
                cmd = "\0"
            default:
                cmd = "\0"
            }

            if !hasNumber() && cmd != "Z" && cmd != "z" {
                continue
            }
        }
        return path
    }

    public struct CubicSegment: Sendable {
        public let c1: CGPoint
        public let c2: CGPoint
        public let end: CGPoint
    }

    /// Standard SVG endpoint-to-center arc parameterization converted to <= 90 deg cubic Beziers.
    public static func arcToBeziers(
        x1: Double, y1: Double,
        rx rawRx: Double, ry rawRy: Double,
        rotationDeg: Double,
        largeArc: Bool, sweep: Bool,
        x2: Double, y2: Double
    ) -> [CubicSegment] {
        if x1 == x2 && y1 == y2 { return [] }
        var rx = abs(rawRx)
        var ry = abs(rawRy)
        if rx == 0 || ry == 0 {
            let p = CGPoint(x: x2, y: y2)
            return [CubicSegment(c1: CGPoint(x: x1, y: y1), c2: p, end: p)]
        }

        let phi = rotationDeg * .pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (x1 - x2) / 2.0
        let dy2 = (y1 - y2) / 2.0
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        let excess = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if excess > 1.0 {
            let factor = sqrt(excess)
            rx *= factor
            ry *= factor
        }

        let rx2 = rx * rx
        let ry2 = ry * ry
        let x1p2 = x1p * x1p
        let y1p2 = y1p * y1p

        let num = max(0.0, rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2)
        let den = rx2 * y1p2 + ry2 * x1p2
        let coef = (largeArc == sweep ? -1.0 : 1.0) * (den > 0 ? sqrt(num / den) : 0.0)
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * -(ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) / 2.0
        let cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) / 2.0

        func angle(ux: Double, uy: Double, vx: Double, vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let mag = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            let ratio = max(-1.0, min(1.0, mag > 0 ? dot / mag : 1.0))
            let sign = (ux * vy - uy * vx) < 0 ? -1.0 : 1.0
            return sign * acos(ratio)
        }

        let ux = (x1p - cxp) / rx
        let uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx
        let vy = (-y1p - cyp) / ry

        let theta1 = angle(ux: 1, uy: 0, vx: ux, vy: uy)
        var dTheta = angle(ux: ux, uy: uy, vx: vx, vy: vy)
        if !sweep && dTheta > 0 { dTheta -= 2.0 * .pi }
        if sweep && dTheta < 0 { dTheta += 2.0 * .pi }

        let count = max(1, Int(ceil(abs(dTheta) / (.pi / 2.0))))
        let step = dTheta / Double(count)
        let alpha = (4.0 / 3.0) * tan(step / 4.0)

        func map(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(
                x: cosPhi * (rx * x) - sinPhi * (ry * y) + cx,
                y: sinPhi * (rx * x) + cosPhi * (ry * y) + cy
            )
        }

        var result: [CubicSegment] = []
        result.reserveCapacity(count)
        for k in 0..<count {
            let t0 = theta1 + Double(k) * step
            let t1 = t0 + step
            let cos0 = cos(t0), sin0 = sin(t0)
            let cos1 = cos(t1), sin1 = sin(t1)
            let c1 = map(cos0 - alpha * sin0, sin0 + alpha * cos0)
            let c2 = map(cos1 + alpha * sin1, sin1 - alpha * cos1)
            let end = (k == count - 1) ? CGPoint(x: x2, y: y2) : map(cos1, sin1)
            result.append(CubicSegment(c1: c1, c2: c2, end: end))
        }
        return result
    }
}

// MARK: - Embedded Icon Registry

public final class IconBank: @unchecked Sendable {
    public static let shared = IconBank()
    private var cache: [String: SVGIcon] = [:]
    private let lock = NSLock()

    public func icon(named name: String) -> SVGIcon? {
        lock.lock()
        if let existing = cache[name] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        guard let url = Self.findIconURL(named: name),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        let parsed = SVGParser.parse(content)
        lock.lock()
        cache[name] = parsed
        lock.unlock()
        return parsed
    }

    private static func findIconURL(named name: String) -> URL? {
        // 1. SwiftPM module bundle
        if let url = Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "icons") {
            return url
        }
        // 2. App bundle Resources/icons
        if let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "icons") {
            return url
        }
        // 3. Nested VShot_VShotCore.bundle inside app bundle
        if let resURL = Bundle.main.resourceURL {
            let nested = resURL
                .appendingPathComponent("VShot_VShotCore.bundle")
                .appendingPathComponent("Contents/Resources/icons/\(name).svg")
            if FileManager.default.fileExists(atPath: nested.path) {
                return nested
            }
            let flatNested = resURL
                .appendingPathComponent("VShot_VShotCore.bundle/icons/\(name).svg")
            if FileManager.default.fileExists(atPath: flatNested.path) {
                return flatNested
            }
        }
        return nil
    }
}
