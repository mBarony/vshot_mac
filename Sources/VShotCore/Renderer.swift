import Foundation
import CoreGraphics
import AppKit

// MARK: - CoreGraphics Vector & Scene Renderer

public enum Renderer {
    // MARK: Bitmap Context Helpers

    public static func makeContext(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }
        // Top-down coordinate system matching VRect/VPoint
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        return ctx
    }

    /// Draws a CGImage right-side up into a top-down (y-down) CGContext.
    public static func drawImageTopDown(
        _ image: CGImage,
        in rect: CGRect,
        ctx: CGContext,
        interpolation: CGInterpolationQuality = .high
    ) {
        guard rect.width > 0, rect.height > 0 else { return }
        ctx.saveGState()
        ctx.interpolationQuality = interpolation
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        ctx.restoreGState()
    }

    public static func cropImage(_ image: CGImage, to rect: VRect) -> CGImage? {
        let clamped = rect.overlap(VRect(x: 0, y: 0, width: image.width, height: image.height))
        guard clamped.width > 0, clamped.height > 0 else { return nil }
        if clamped.x == 0 && clamped.y == 0 && clamped.width == image.width && clamped.height == image.height {
            return image
        }
        return image.cropping(to: clamped.cgRect)
    }

    public static func scaledSide(_ side: Int, factor: Double) -> Int {
        max(Int((Double(side) * factor).rounded()), 1)
    }

    public static func resizeImage(_ image: CGImage, factor: Double) -> CGImage? {
        if abs(factor - 1.0) < 0.0001 { return image }
        let nw = scaledSide(image.width, factor: factor)
        let nh = scaledSide(image.height, factor: factor)
        guard let ctx = makeContext(width: nw, height: nh) else { return nil }
        drawImageTopDown(image, in: CGRect(x: 0, y: 0, width: nw, height: nh), ctx: ctx, interpolation: .high)
        return ctx.makeImage()
    }

    // MARK: Full Scene Render Pipeline

    public static func renderScene(source: CGImage, scene: Scene, skipIndex: Int = -1) -> CGImage? {
        guard let base = cropImage(source, to: scene.crop) else { return nil }
        let w = base.width
        let h = base.height
        guard let ctx = makeContext(width: w, height: h) else { return nil }
        drawImageTopDown(base, in: CGRect(x: 0, y: 0, width: w, height: h), ctx: ctx, interpolation: .none)

        let bounds = VRect(x: 0, y: 0, width: w, height: h)
        var counterNum = 1
        for (idx, shape) in scene.shapes.enumerated() {
            if idx == skipIndex {
                if shape.tool == .counter { counterNum += 1 }
                continue
            }
            guard shape.tool.isDrawingTool else { continue }
            let localArea = shape.area.offset(dx: -scene.crop.x, dy: -scene.crop.y)
            let localLens = (shape.tool == .magnifier)
                ? shape.lensRect.offset(dx: -scene.crop.x, dy: -scene.crop.y)
                : nil
            let number = (shape.tool == .counter) ? counterNum : 0
            if shape.tool == .counter { counterNum += 1 }

            let backdropSnapshot: CGImage? = (shape.tool == .blur || shape.tool == .magnifier) ? ctx.makeImage() : nil
            drawShape(
                shape,
                area: localArea,
                lensArea: localLens,
                thickness: CGFloat(shape.thickness),
                counterNumber: number,
                bounds: bounds,
                backingImage: backdropSnapshot,
                in: ctx
            )
        }

        guard var composed = ctx.makeImage() else { return nil }

        if let backdrop = scene.backdrop {
            if let wrapped = wrapBackdrop(composed, backdrop: backdrop) {
                composed = wrapped
            }
        }

        if abs(scene.factor - 1.0) >= 0.0001 {
            if let resized = resizeImage(composed, factor: scene.factor) {
                composed = resized
            }
        }

        return composed
    }

    // MARK: Corner & Path Helpers

    public static func markCorner(mark: Shape, thickness: CGFloat) -> CGFloat {
        let base = max(CGFloat(mark.thickness), 1.0)
        return (CGFloat(EditorConstants.cornerRadius) * thickness / base).rounded()
    }

    public static func roundedRectPath(_ rect: CGRect, radius: CGFloat, maxRatio: CGFloat = 1.0 / 3.0) -> CGPath {
        let r = min(radius, min(rect.width, rect.height) * maxRatio)
        if r < 1.0 || rect.width < 1 || rect.height < 1 {
            return CGPath(rect: rect, transform: nil)
        }
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    // MARK: Shape Dispatch

    public static func drawShape(
        _ mark: Shape,
        area: VRect,
        lensArea: VRect? = nil,
        thickness: CGFloat,
        counterNumber: Int = 1,
        bounds: VRect = VRect(),
        backingImage: CGImage? = nil,
        in ctx: CGContext
    ) {
        switch mark.tool {
        case .rectangle:
            drawRectangle(mark, area: area, thickness: thickness, in: ctx)
        case .oval:
            drawOval(mark, area: area, thickness: thickness, in: ctx)
        case .line:
            drawLine(mark, area: area, thickness: thickness, in: ctx)
        case .arrow:
            drawArrow(mark, area: area, thickness: thickness, in: ctx)
        case .freehand:
            drawStroke(mark, area: area, thickness: thickness, alpha: 255, in: ctx)
        case .highlighter:
            drawStroke(mark, area: area, thickness: thickness, alpha: EditorConstants.highlightAlpha, in: ctx)
        case .counter:
            drawCounter(mark, area: area, thickness: thickness, number: counterNumber, in: ctx)
        case .text:
            drawText(mark, area: area, thickness: thickness, in: ctx)
        case .blur:
            if let backing = backingImage {
                drawBlur(mark, area: area, backingImage: backing, in: ctx)
            }
        case .magnifier:
            if let backing = backingImage {
                let lens = lensArea ?? mark.lensRect
                drawMagnifier(mark, area: area, lens: lens, thickness: thickness, backingImage: backing, in: ctx)
            }
        case .ruler:
            drawRuler(mark, area: area, thickness: thickness, bounds: bounds, in: ctx)
        case .select, .backdrop:
            break
        }
    }

    // MARK: A. Rectangle & Oval

    public static func drawRectangle(_ mark: Shape, area: VRect, thickness: CGFloat, in ctx: CGContext) {
        guard area.width >= 1 && area.height >= 1 else { return }
        let rect = area.cgRect
        let path: CGPath
        if mark.style.rounded {
            path = roundedRectPath(rect, radius: markCorner(mark: mark, thickness: thickness))
        } else {
            path = CGPath(rect: rect, transform: nil)
        }
        ctx.saveGState()
        if mark.style.filled {
            ctx.setFillColor(mark.color.cgColor(alphaByte: mark.style.fillOpacity))
            ctx.addPath(path)
            ctx.fillPath()
        }
        ctx.setStrokeColor(mark.color.cgColor())
        ctx.setLineWidth(max(thickness, 0.5))
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    public static func drawOval(_ mark: Shape, area: VRect, thickness: CGFloat, in ctx: CGContext) {
        guard area.width >= 1 && area.height >= 1 else { return }
        let rect = area.cgRect
        let path = CGPath(ellipseIn: rect, transform: nil)
        ctx.saveGState()
        if mark.style.filled {
            ctx.setFillColor(mark.color.cgColor(alphaByte: mark.style.fillOpacity))
            ctx.addPath(path)
            ctx.fillPath()
        }
        ctx.setStrokeColor(mark.color.cgColor())
        ctx.setLineWidth(max(thickness, 0.5))
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: B. Line

    public static func drawLine(_ mark: Shape, area: VRect, thickness: CGFloat, in ctx: CGContext) {
        guard area.width >= 1 || area.height >= 1 else { return }
        let dummy = Shape(tool: .line, area: area, origin: mark.origin)
        let (from, to) = dummy.lineEnds()
        let lw = max(thickness, 0.5)
        ctx.saveGState()
        ctx.setStrokeColor(mark.color.cgColor())
        ctx.setLineWidth(lw)
        ctx.setLineCap(.round)
        if mark.style.dashed {
            ctx.setLineDash(phase: 0, lengths: [0.01, max(lw * 2.2, 3.0)])
        }
        ctx.move(to: from.cgPoint)
        ctx.addLine(to: to.cgPoint)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: C. Arrow (4 Heads)

    public struct ArrowHeadGeometry: Sendable {
        public let base: CGPoint
        public let wing1: CGPoint
        public let wing2: CGPoint
        public let along: CGPoint
        public let across: CGPoint
        public let length: Double
    }

    public static func arrowHead(from: CGPoint, to: CGPoint, thickness: Double) -> ArrowHeadGeometry {
        let dx = Double(to.x - from.x)
        let dy = Double(to.y - from.y)
        let length = hypot(dx, dy)
        if length < 1.0 {
            return ArrowHeadGeometry(base: to, wing1: to, wing2: to, along: .zero, across: .zero, length: length)
        }
        let ax = dx / length
        let ay = dy / length
        let px = -ay
        let py = ax

        let reach = min(thickness * 3.5, length * 0.8)
        let spread = reach * (2.0 / 3.5)

        let bx = Double(to.x) - ax * reach
        let by = Double(to.y) - ay * reach
        let w1 = CGPoint(x: bx + px * spread, y: by + py * spread)
        let w2 = CGPoint(x: bx - px * spread, y: by - py * spread)
        return ArrowHeadGeometry(
            base: CGPoint(x: bx, y: by),
            wing1: w1,
            wing2: w2,
            along: CGPoint(x: ax, y: ay),
            across: CGPoint(x: px, y: py),
            length: length
        )
    }

    public static func drawArrow(_ mark: Shape, area: VRect, thickness: CGFloat, in ctx: CGContext) {
        let dummy = Shape(tool: .arrow, area: area, origin: mark.origin)
        let (fromI, toI) = dummy.lineEnds()
        let from = fromI.cgPoint
        let to = toI.cgPoint
        let t = Double(max(thickness, 0.5))
        let geom = arrowHead(from: from, to: to, thickness: t)
        if geom.length < 1.0 { return }

        ctx.saveGState()
        switch mark.style.head {
        case .block, .tapered:
            let tailMult = (mark.style.head == .block) ? 0.6 : 0.12
            let neckMult = 0.6
            let tail = t * tailMult
            let neck = t * neckMult
            let px = Double(geom.across.x)
            let py = Double(geom.across.y)

            let pts: [CGPoint] = [
                CGPoint(x: Double(from.x) + px * tail, y: Double(from.y) + py * tail),
                CGPoint(x: Double(geom.base.x) + px * neck, y: Double(geom.base.y) + py * neck),
                geom.wing1,
                to,
                geom.wing2,
                CGPoint(x: Double(geom.base.x) - px * neck, y: Double(geom.base.y) - py * neck),
                CGPoint(x: Double(from.x) - px * tail, y: Double(from.y) - py * tail)
            ]
            ctx.setFillColor(mark.color.cgColor())
            ctx.addLines(between: pts)
            ctx.closePath()
            ctx.fillPath()

        case .simple, .double:
            ctx.setStrokeColor(mark.color.cgColor())
            ctx.setLineWidth(CGFloat(t))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.move(to: from)
            ctx.addLine(to: to)
            ctx.move(to: to)
            ctx.addLine(to: geom.wing1)
            ctx.move(to: to)
            ctx.addLine(to: geom.wing2)
            if mark.style.head == .double {
                let back = arrowHead(from: to, to: from, thickness: t)
                ctx.move(to: from)
                ctx.addLine(to: back.wing1)
                ctx.move(to: from)
                ctx.addLine(to: back.wing2)
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // MARK: D. Freehand & Highlighter (Cardinal Spline, tension = 0.5)

    public static func drawStroke(_ mark: Shape, area: VRect, thickness: CGFloat, alpha: UInt8, in ctx: CGContext) {
        guard !mark.points.isEmpty else { return }
        let remapped = mark.points.map { SelectionMath.remap($0, from: mark.area, to: area).cgPoint }
        let allSame = remapped.allSatisfy { $0 == remapped[0] }

        ctx.saveGState()
        let lw = max(thickness, 1.0)
        if allSame {
            let p = remapped[0]
            let r = lw / 2.0
            ctx.setFillColor(mark.color.cgColor(alphaByte: alpha))
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: lw, height: lw))
            ctx.restoreGState()
            return
        }

        // Convert Cardinal Spline (tension = 0.5, i.e., Catmull-Rom) to cubic Beziers
        let path = CGMutablePath()
        path.move(to: remapped[0])
        let n = remapped.count
        if n == 2 {
            path.addLine(to: remapped[1])
        } else {
            let factor: CGFloat = 1.0 / 6.0 // tension 0.5 => (1 - t)/3 = 1/6 for standard cardinal
            for i in 0..<(n - 1) {
                let p0 = remapped[max(i - 1, 0)]
                let p1 = remapped[i]
                let p2 = remapped[i + 1]
                let p3 = remapped[min(i + 2, n - 1)]
                let c1 = CGPoint(x: p1.x + (p2.x - p0.x) * factor, y: p1.y + (p2.y - p0.y) * factor)
                let c2 = CGPoint(x: p2.x - (p3.x - p1.x) * factor, y: p2.y - (p3.y - p1.y) * factor)
                path.addCurve(to: p2, control1: c1, control2: c2)
            }
        }

        ctx.setStrokeColor(mark.color.cgColor(alphaByte: alpha))
        ctx.setLineWidth(lw)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: E. Counter (3 Balloon Shapes)

    public static func drawCounter(_ mark: Shape, area: VRect, thickness: CGFloat, number: Int, in ctx: CGContext) {
        let cx = Double(area.x) + Double(area.width) / 2.0
        let cy = Double(area.y) + Double(area.height) / 2.0
        let r = max(SelectionMath.counterRadius(thickness: Double(thickness)), 1.0)
        let angle = SelectionMath.tipAngle(of: mark)

        func along(_ dist: Double, _ a: Double) -> CGPoint {
            CGPoint(x: cx + cos(a) * dist, y: cy + sin(a) * dist)
        }

        ctx.saveGState()
        ctx.setFillColor(mark.color.cgColor())

        switch mark.style.tip {
        case .none:
            break
        case .thin:
            let pts = [
                along(r * 0.8, angle - 0.45),
                along(r * 1.5, angle),
                along(r * 0.8, angle + 0.45)
            ]
            ctx.addLines(between: pts)
            ctx.closePath()
            ctx.fillPath()
        case .thick:
            let pts = [
                CGPoint(x: cx, y: cy),
                along(r, angle - .pi / 4.0),
                along(r * sqrt(2.0), angle),
                along(r, angle + .pi / 4.0)
            ]
            ctx.addLines(between: pts)
            ctx.closePath()
            ctx.fillPath()
        }

        ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2.0, height: r * 2.0))

        // Number text
        let fontSize = max(CGFloat(r * 1.1), 1.0)
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let label = "\(max(number, 1))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: label, attributes: attrs)
        let sz = str.size()
        drawAttributedString(str, in: CGRect(x: cx - sz.width / 2.0, y: cy - sz.height / 2.0, width: sz.width + 2, height: sz.height + 2), ctx: ctx)
        ctx.restoreGState()
    }

    // MARK: F. Text (Measurement + Balloon / Plain Drawing)

    public static func textHeight(thickness: CGFloat) -> CGFloat {
        max(CGFloat(Int(thickness * CGFloat(EditorConstants.textScale))), 1.0)
    }

    public static func textPadding(height: CGFloat) -> CGFloat {
        max(floor(height / 3.0), 2.0)
    }

    public static func textFont(height: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: max(height * 0.82, 1.0), weight: .semibold)
    }

    public static func textAttributes(height: CGFloat, color: VColor) -> [NSAttributedString.Key: Any] {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        para.alignment = .left
        return [
            .font: textFont(height: height),
            .foregroundColor: NSColor(cgColor: color.cgColor()) ?? .white,
            .paragraphStyle: para
        ]
    }

    public static func measureTextHeight(_ text: String, width: CGFloat, height: CGFloat) -> CGFloat {
        let content = text.isEmpty ? "|" : text
        let attrs = textAttributes(height: height, color: .white)
        let attrStr = NSAttributedString(string: content, attributes: attrs)
        let bounds = attrStr.boundingRect(
            with: NSSize(width: max(width, 1.0), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let lineH = ceil(textFont(height: height).ascender - textFont(height: height).descender + textFont(height: height).leading)
        // Account for trailing newline adding an empty line visually
        let extraLine: CGFloat = content.hasSuffix("\n") ? lineH : 0
        return max(ceil(bounds.height) + extraLine, max(lineH, 1.0))
    }

    public static func textFit(area: VRect, text: String, thickness: Int) -> VRect {
        let h = textHeight(thickness: CGFloat(thickness))
        let pad = textPadding(height: h)
        let innerW = max(CGFloat(area.width) - 2.0 * pad, 1.0)
        let measuredH = measureTextHeight(text, width: innerW, height: h)
        let totalH = Int(ceil(measuredH + 2.0 * pad))
        return VRect(x: area.x, y: area.y, width: area.width, height: max(totalH, 1))
    }

    public static func drawText(_ mark: Shape, area: VRect, thickness: CGFloat, in ctx: CGContext) {
        guard area.width >= 1 && area.height >= 1 else { return }
        let h = textHeight(thickness: thickness)
        let pad = textPadding(height: h)

        ctx.saveGState()
        if mark.style.filled {
            let path = roundedRectPath(area.cgRect, radius: markCorner(mark: mark, thickness: thickness))
            ctx.setFillColor(mark.color.cgColor())
            ctx.addPath(path)
            ctx.fillPath()
        }

        let fg: VColor = mark.style.filled ? .white : mark.color
        let attrs = textAttributes(height: h, color: fg)
        let attrStr = NSAttributedString(string: mark.text, attributes: attrs)
        let textRect = CGRect(
            x: CGFloat(area.x) + pad,
            y: CGFloat(area.y) + pad,
            width: max(CGFloat(area.width) - 2.0 * pad, 1.0),
            height: max(CGFloat(area.height) - pad, 1.0)
        )
        drawAttributedString(attrStr, in: textRect, ctx: ctx)
        ctx.restoreGState()
    }

    public static func drawAttributedString(_ str: NSAttributedString, in rect: CGRect, ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = nsCtx
        str.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: G. Blur & Erase (Exact Box-Average Mosaic + Nearest-Neighbor Upsample)

    public static func makeAveragedMosaicImage(from piece: CGImage, cols: Int, rows: Int) -> CGImage? {
        guard let surf = PixelSurface(image: piece), cols >= 1, rows >= 1 else { return nil }
        let pw = surf.width
        let ph = surf.height
        guard let tinyCtx = makeContext(width: cols, height: rows) else { return nil }

        for r in 0..<rows {
            let y0 = r * ph / rows
            let y1 = max((r + 1) * ph / rows, y0 + 1)
            for c in 0..<cols {
                let x0 = c * pw / cols
                let x1 = max((c + 1) * pw / cols, x0 + 1)
                var sumR = 0, sumG = 0, sumB = 0, count = 0
                for py in y0..<min(y1, ph) {
                    let rowBase = py * surf.bytesPerRow
                    for px in x0..<min(x1, pw) {
                        let idx = rowBase + px * 4
                        sumR += Int(surf.pixels[idx])
                        sumG += Int(surf.pixels[idx + 1])
                        sumB += Int(surf.pixels[idx + 2])
                        count += 1
                    }
                }
                if count > 0 {
                    let color = VColor(
                        r: UInt8(sumR / count),
                        g: UInt8(sumG / count),
                        b: UInt8(sumB / count)
                    )
                    tinyCtx.setFillColor(color.cgColor())
                    tinyCtx.fill(CGRect(x: c, y: r, width: 1, height: 1))
                }
            }
        }
        return tinyCtx.makeImage()
    }

    public static func drawBlur(_ mark: Shape, area: VRect, backingImage: CGImage, in ctx: CGContext) {
        let clamped = area.overlap(VRect(x: 0, y: 0, width: backingImage.width, height: backingImage.height))
        guard clamped.width >= 1 && clamped.height >= 1 else { return }
        guard let piece = backingImage.cropping(to: clamped.cgRect) else { return }

        let cols: Int
        let rows: Int
        if mark.style.erase {
            cols = 1
            rows = 1
        } else {
            let block = max(mark.thickness * EditorConstants.blurGrain, 2)
            cols = max(mark.area.width / block, 1)
            rows = max(mark.area.height / block, 1)
        }
        guard let tinyImg = makeAveragedMosaicImage(from: piece, cols: cols, rows: rows) else { return }
        drawImageTopDown(tinyImg, in: clamped.cgRect, ctx: ctx, interpolation: .none)
    }

    // MARK: H. Magnifier

    public static func drawMagnifier(
        _ mark: Shape,
        area: VRect,
        lens: VRect,
        thickness: CGFloat,
        backingImage: CGImage,
        in ctx: CGContext
    ) {
        guard area.width >= 1, area.height >= 1, lens.width >= 1, lens.height >= 1 else { return }
        let srcClamped = area.overlap(VRect(x: 0, y: 0, width: backingImage.width, height: backingImage.height))
        guard srcClamped.width >= 1, srcClamped.height >= 1,
              let piece = backingImage.cropping(to: srcClamped.cgRect) else { return }

        let corner = markCorner(mark: mark, thickness: thickness)
        let srcPath: CGPath = mark.style.rounded
            ? CGPath(ellipseIn: area.cgRect, transform: nil)
            : roundedRectPath(area.cgRect, radius: corner)
        let lensPath: CGPath = mark.style.rounded
            ? CGPath(ellipseIn: lens.cgRect, transform: nil)
            : CGPath(rect: lens.cgRect, transform: nil)

        // 1. Connecting line clipped OUTSIDE both source and lens interiors
        ctx.saveGState()
        let outerBounds = CGRect(x: -10000, y: -10000, width: 30000, height: 30000)
        let clipPath = CGMutablePath()
        clipPath.addRect(outerBounds)
        clipPath.addPath(srcPath)
        clipPath.addPath(lensPath)
        ctx.addPath(clipPath)
        ctx.clip(using: .evenOdd)

        ctx.setStrokeColor(mark.color.cgColor())
        ctx.setLineWidth(max(thickness, 0.5))
        ctx.setLineCap(.round)
        ctx.move(to: area.center.cgPoint)
        ctx.addLine(to: lens.center.cgPoint)
        ctx.strokePath()
        ctx.restoreGState()

        // 2. Magnified pixels inside lens (nearest-neighbor for crisp pixel inspection)
        ctx.saveGState()
        ctx.addPath(lensPath)
        ctx.clip()
        drawImageTopDown(piece, in: lens.cgRect, ctx: ctx, interpolation: .none)
        ctx.restoreGState()

        // 3. Outlines (lens then source)
        if mark.style.rounded {
            let outline = Shape(tool: .oval, area: lens, color: mark.color, thickness: mark.thickness, style: Style())
            drawOval(outline, area: lens, thickness: thickness, in: ctx)
            drawOval(outline, area: area, thickness: thickness, in: ctx)
        } else {
            let outline = Shape(tool: .rectangle, area: lens, color: mark.color, thickness: mark.thickness, style: Style(rounded: true))
            drawRectangle(outline, area: lens, thickness: thickness, in: ctx)
            drawRectangle(outline, area: area, thickness: thickness, in: ctx)
        }
    }

    // MARK: I. Backdrop

    public static func backdropRadius(margin: Int, innerWidth: Int, innerHeight: Int, rounded: Bool) -> CGFloat {
        guard rounded else { return 0 }
        let wanted = max(margin / 3, 4)
        return CGFloat(min(wanted, min(innerWidth, innerHeight) / 3))
    }

    public static func wrapBackdrop(_ inner: CGImage, backdrop: Shape) -> CGImage? {
        let margin = max(backdrop.thickness * EditorConstants.backdropStep, 0)
        let outW = inner.width + margin * 2
        let outH = inner.height + margin * 2
        guard let ctx = makeContext(width: outW, height: outH) else { return nil }

        // Background fill
        ctx.setFillColor(backdrop.color.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))

        let seat = CGRect(x: CGFloat(margin), y: CGFloat(margin), width: CGFloat(inner.width), height: CGFloat(inner.height))
        let radius = backdropRadius(margin: margin, innerWidth: inner.width, innerHeight: inner.height, rounded: backdrop.style.rounded)

        // Concentric shadow layers (matching VShot exact visual feel)
        if backdrop.style.shadow {
            let layers = min(EditorConstants.shadowLayers, margin - EditorConstants.shadowDrop - 2)
            if layers > 0 {
                ctx.saveGState()
                // Exclude inner seat so shadow only paints outside
                let clipPath = CGMutablePath()
                clipPath.addRect(CGRect(x: 0, y: 0, width: outW, height: outH))
                clipPath.addPath(roundedRectPath(seat, radius: radius, maxRatio: 0.5))
                ctx.addPath(clipPath)
                ctx.clip(using: .evenOdd)

                ctx.setFillColor(VColor.black.cgColor(alphaByte: EditorConstants.shadowAlpha))
                for layer in stride(from: layers, through: 1, by: -1) {
                    let l = CGFloat(layer)
                    let box = CGRect(
                        x: seat.minX - l,
                        y: seat.minY - l + CGFloat(EditorConstants.shadowDrop),
                        width: seat.width + l * 2,
                        height: seat.height + l * 2
                    )
                    ctx.addPath(roundedRectPath(box, radius: radius + l, maxRatio: 0.5))
                    ctx.fillPath()
                }
                ctx.restoreGState()
            }
        }

        // Clipped inner image
        ctx.saveGState()
        ctx.addPath(roundedRectPath(seat, radius: radius, maxRatio: 0.5))
        ctx.clip()
        drawImageTopDown(inner, in: seat, ctx: ctx, interpolation: .none)
        ctx.restoreGState()

        return ctx.makeImage()
    }

    // MARK: J. Ruler

    public static func drawRuler(
        _ mark: Shape,
        area: VRect,
        thickness: CGFloat,
        bounds: VRect,
        in ctx: CGContext
    ) {
        let dummy = Shape(tool: .ruler, area: area, origin: mark.origin)
        let (fromI, toI) = dummy.lineEnds()
        let from = fromI.cgPoint
        let to = toI.cgPoint
        let dx = Double(to.x - from.x)
        let dy = Double(to.y - from.y)
        let visualLen = hypot(dx, dy)
        let lw = max(thickness, 0.5)
        let ratio = Double(thickness) / Double(max(mark.thickness, 1))

        ctx.saveGState()
        ctx.setStrokeColor(mark.color.cgColor())
        ctx.setLineWidth(lw)
        ctx.setLineCap(.round)

        if visualLen >= 1.0 {
            ctx.move(to: from)
            ctx.addLine(to: to)

            let px = -dy / visualLen
            let py = dx / visualLen
            let reach = Double(mark.thickness * 2 + 3) * ratio

            ctx.move(to: CGPoint(x: Double(from.x) - px * reach, y: Double(from.y) - py * reach))
            ctx.addLine(to: CGPoint(x: Double(from.x) + px * reach, y: Double(from.y) + py * reach))
            ctx.move(to: CGPoint(x: Double(to.x) - px * reach, y: Double(to.y) - py * reach))
            ctx.addLine(to: CGPoint(x: Double(to.x) + px * reach, y: Double(to.y) + py * reach))
            ctx.strokePath()
        }

        // Length label pill (measured in original capture pixels!)
        let pixelLength = RulerMath.length(of: mark.area)
        let label = "\(pixelLength)px"
        let fontHeight = max(CGFloat(Int(10.0 * ratio + Double(thickness) * 2.0)), 8.0)
        let font = NSFont.systemFont(ofSize: fontHeight * 0.85, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: label, attributes: attrs)
        let sz = attrStr.size()
        let pad = max(Int(fontHeight / 4.0), 2)
        let gap = Int(Double(thickness) + Double(pad) + 2.0 * ratio)
        let pillW = Int(ceil(sz.width)) + pad * 2
        let pillH = Int(ceil(sz.height)) + pad

        let pill = RulerMath.labelBox(
            from: fromI,
            to: toI,
            area: area,
            pillWidth: pillW,
            pillHeight: pillH,
            gap: gap,
            bounds: bounds
        )
        let pillPath = roundedRectPath(pill.cgRect, radius: CGFloat(max(pad, 2)), maxRatio: 0.5)
        ctx.setFillColor(mark.color.cgColor())
        ctx.addPath(pillPath)
        ctx.fillPath()

        let textOrigin = CGPoint(
            x: CGFloat(pill.x) + (CGFloat(pill.width) - sz.width) / 2.0,
            y: CGFloat(pill.y) + (CGFloat(pill.height) - sz.height) / 2.0
        )
        drawAttributedString(attrStr, in: CGRect(origin: textOrigin, size: CGSize(width: sz.width + 2, height: sz.height + 2)), ctx: ctx)
        ctx.restoreGState()
    }

    // MARK: Chrome Helpers (Panels, Shadows, Handles)

    public static func drawPanelShadow(_ area: VRect, radius: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        let outer = CGRect(x: -10000, y: -10000, width: 30000, height: 30000)
        let clip = CGMutablePath()
        clip.addRect(outer)
        clip.addPath(roundedRectPath(area.cgRect, radius: radius, maxRatio: 0.5))
        ctx.addPath(clip)
        ctx.clip(using: .evenOdd)

        ctx.setFillColor(VColor.black.cgColor(alphaByte: 9))
        for layer in 1...8 {
            let box = area.grown(by: layer).offset(dx: 0, dy: 3)
            ctx.addPath(roundedRectPath(box.cgRect, radius: radius + CGFloat(layer), maxRatio: 0.5))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    public static func drawPanel(_ area: VRect, fill: VColor, in ctx: CGContext) {
        let r = CGFloat(EditorConstants.chromeRadius)
        drawPanelShadow(area, radius: r, in: ctx)

        ctx.saveGState()
        ctx.setFillColor(ThemeColors.panelBorder.cgColor())
        ctx.addPath(roundedRectPath(area.cgRect, radius: r, maxRatio: 0.5))
        ctx.fillPath()

        let inner = area.grown(by: -1)
        ctx.setFillColor(fill.cgColor())
        ctx.addPath(roundedRectPath(inner.cgRect, radius: max(r - 1, 1), maxRatio: 0.5))
        ctx.fillPath()
        ctx.restoreGState()
    }

    public static func drawRoundedFace(_ area: VRect, fill: VColor, radius: CGFloat = CGFloat(EditorConstants.buttonRadius), in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(fill.cgColor())
        ctx.addPath(roundedRectPath(area.cgRect, radius: radius, maxRatio: 0.5))
        ctx.fillPath()
        ctx.restoreGState()
    }

    public static func drawHandle(at center: VPoint, in ctx: CGContext) {
        let r = CGFloat(EditorConstants.handleSize) / 2.0
        let cx = CGFloat(center.x)
        let cy = CGFloat(center.y)
        ctx.saveGState()
        ctx.setFillColor(ThemeColors.handleBorder.cgColor())
        ctx.fillEllipse(in: CGRect(x: cx - (r + 1), y: cy - (r + 1), width: (r + 1) * 2, height: (r + 1) * 2))
        ctx.setFillColor(ThemeColors.handleFill.cgColor())
        ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }

    public static func drawSelectionFrame(_ area: VRect, in ctx: CGContext) {
        let frame = area.grown(by: 2)
        ctx.saveGState()
        ctx.setStrokeColor(VColor.white.cgColor())
        ctx.setLineWidth(1.0)
        ctx.stroke(frame.cgRect.insetBy(dx: 0.5, dy: 0.5))
        ctx.restoreGState()
    }

    public static func drawDragMarker(_ area: VRect, in ctx: CGContext) {
        guard area.width >= 1 && area.height >= 1 else { return }
        ctx.saveGState()
        ctx.setLineWidth(1.0)
        ctx.setStrokeColor(VColor.white.cgColor())
        ctx.stroke(area.cgRect.insetBy(dx: 0.5, dy: 0.5))
        ctx.setStrokeColor(VColor.black.cgColor())
        ctx.stroke(area.grown(by: 1).cgRect.insetBy(dx: 0.5, dy: 0.5))
        ctx.restoreGState()
    }
}
