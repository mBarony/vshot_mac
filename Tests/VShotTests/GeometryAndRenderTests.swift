import Foundation
import CoreGraphics
import Testing
@testable import VShotCore

@Suite("Geometry & Render Tests")
struct GeometryAndRenderTests {
    private func makeSolidImage(width: Int, height: Int, color: VColor) throws -> CGImage {
        let ctx = try #require(Renderer.makeContext(width: width, height: height))
        ctx.setFillColor(color.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(ctx.makeImage())
    }

    private func renderSurface(source: CGImage, scene: Scene) throws -> PixelSurface {
        let img = try #require(Renderer.renderScene(source: source, scene: scene))
        return try #require(PixelSurface(image: img))
    }

    @Test func pixelOrientationAndChannelOrder() throws {
        let ctx = try #require(Renderer.makeContext(width: 40, height: 40))
        ctx.setFillColor(VColor.red.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        ctx.setFillColor(VColor.green.cgColor())
        ctx.fill(CGRect(x: 20, y: 0, width: 20, height: 20))
        ctx.setFillColor(VColor.blue.cgColor())
        ctx.fill(CGRect(x: 0, y: 20, width: 20, height: 20))
        ctx.setFillColor(VColor.yellow.cgColor())
        ctx.fill(CGRect(x: 20, y: 20, width: 20, height: 20))

        let img = try #require(ctx.makeImage())
        let s = try #require(PixelSurface(image: img))
        #expect(s.pixel(at: 5, 5) == .red)
        #expect(s.pixel(at: 30, 5) == .green)
        #expect(s.pixel(at: 5, 30) == .blue)
        #expect(s.pixel(at: 30, 30) == .yellow)
    }

    @Test func rectangleAndOvalFillModes() throws {
        let base = try makeSolidImage(width: 100, height: 100, color: .white)
        let box = VRect(x: 10, y: 10, width: 80, height: 80)

        for tool in [Tool.rectangle, Tool.oval] {
            let outlineScene = Scene(
                crop: VRect(x: 0, y: 0, width: 100, height: 100),
                shapes: [Shape(tool: tool, area: box, color: .red, thickness: 4, style: Style(filled: false, opaque: false))]
            )
            let s1 = try renderSurface(source: base, scene: outlineScene)
            #expect(s1.pixel(at: 50, 50) == .white)
            if tool == .oval {
                #expect(s1.pixel(at: 11, 11) == .white)
                let midTop = try #require(s1.pixel(at: 50, 10))
                #expect(Int(midTop.r) > Int(midTop.b))
            }

            let transScene = Scene(
                crop: VRect(x: 0, y: 0, width: 100, height: 100),
                shapes: [Shape(tool: tool, area: box, color: .red, thickness: 4, style: Style(filled: true, opaque: false))]
            )
            let s2 = try renderSurface(source: base, scene: transScene)
            let mid2 = try #require(s2.pixel(at: 50, 50))
            #expect(mid2.r == 255)
            #expect(mid2.g > 100 && mid2.g < 250)

            let opaqueScene = Scene(
                crop: VRect(x: 0, y: 0, width: 100, height: 100),
                shapes: [Shape(tool: tool, area: box, color: .red, thickness: 4, style: Style(filled: true, opaque: true))]
            )
            let s3 = try renderSurface(source: base, scene: opaqueScene)
            #expect(s3.pixel(at: 50, 50) == .red)
        }
    }

    @Test func shiftSnapAnglesAndSquare() {
        let origin = VPoint(100, 100)
        #expect(SelectionMath.shiftSnap(tool: .arrow, origin: origin, cursor: VPoint(200, 110)) == VPoint(200, 100))
        #expect(SelectionMath.shiftSnap(tool: .line, origin: origin, cursor: VPoint(108, 200)) == VPoint(100, 200))
        #expect(SelectionMath.shiftSnap(tool: .ruler, origin: origin, cursor: VPoint(200, 180)) == VPoint(190, 190))
        #expect(SelectionMath.shiftSnap(tool: .rectangle, origin: origin, cursor: VPoint(160, 100)) == VPoint(160, 160))
        #expect(SelectionMath.shiftSnap(tool: .oval, origin: origin, cursor: VPoint(40, 90)) == VPoint(40, 40))
    }

    @Test func lineEndpointDragAndHitTest() {
        let line = Shape(tool: .arrow, area: VRect(x: 10, y: 20, width: 100, height: 0), origin: .topLeft)
        #expect(SelectionMath.isUsable(line.area, tool: .arrow))

        let moved = SelectionMath.movedEndpoint(shape: line, grab: .lineEnd, dx: -150, dy: 40)
        let (from, to) = moved.lineEnds()
        #expect(from == VPoint(10, 20))
        #expect(to == VPoint(-40, 60))

        #expect(SelectionMath.nearSegment(VPoint(60, 23), from: VPoint(10, 20), to: VPoint(110, 20)))
        #expect(!SelectionMath.nearSegment(VPoint(60, 40), from: VPoint(10, 20), to: VPoint(110, 20)))
    }

    @Test func highlighterTranslucencyVsFreehand() throws {
        let base = try makeSolidImage(width: 100, height: 100, color: .black)
        let pts = [VPoint(10, 50), VPoint(90, 50)]
        let box = VRect.bounds(of: pts)

        let freeScene = Scene(
            crop: VRect(x: 0, y: 0, width: 100, height: 100),
            shapes: [Shape(tool: .freehand, area: box, color: .yellow, thickness: 12, points: pts)]
        )
        let hlScene = Scene(
            crop: VRect(x: 0, y: 0, width: 100, height: 100),
            shapes: [Shape(tool: .highlighter, area: box, color: .yellow, thickness: 12, points: pts)]
        )
        let sf = try renderSurface(source: base, scene: freeScene)
        let sh = try renderSurface(source: base, scene: hlScene)

        #expect(sf.pixel(at: 50, 50) == .yellow)
        let hlPx = try #require(sh.pixel(at: 50, 50))
        #expect(hlPx.r > 50 && hlPx.r < 200)
    }

    @Test func blurMosaicAndAverageErase() throws {
        let ctx = try #require(Renderer.makeContext(width: 40, height: 40))
        ctx.setFillColor(VColor.white.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        ctx.setFillColor(VColor.black.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        let src = try #require(ctx.makeImage())

        let mosaicScene = Scene(
            crop: VRect(x: 0, y: 0, width: 40, height: 40),
            shapes: [Shape(tool: .blur, area: VRect(x: 0, y: 0, width: 40, height: 40), thickness: 10, style: Style(erase: false))]
        )
        let sm = try renderSurface(source: src, scene: mosaicScene)
        let topLeftBlock = try #require(sm.pixel(at: 15, 15))
        #expect(topLeftBlock.r > 150 && topLeftBlock.r < 230)
        #expect(sm.pixel(at: 30, 10) == .white)

        let eraseScene = Scene(
            crop: VRect(x: 0, y: 0, width: 40, height: 40),
            shapes: [Shape(tool: .blur, area: VRect(x: 0, y: 0, width: 40, height: 40), thickness: 10, style: Style(erase: true))]
        )
        let se = try renderSurface(source: src, scene: eraseScene)
        #expect(se.pixel(at: 5, 5) == se.pixel(at: 35, 35))
        #expect(se.pixel(at: 35, 35)!.r < 250)
    }

    @Test func magnifierPlacementFlipAndRender() throws {
        let crop = VRect(x: 0, y: 0, width: 400, height: 300)
        let src = VRect(x: 200, y: 150, width: 30, height: 20)
        let lens = MagnifierMath.lensWithin(area: src, origin: .topLeft, crop: crop)
        #expect(lens.width == 90)
        #expect(lens.height == 60)
        #expect(lens.right < src.x)
        #expect(lens.bottom < src.y)

        let cornerSrc = VRect(x: 10, y: 10, width: 30, height: 20)
        let flippedLens = MagnifierMath.lensWithin(area: cornerSrc, origin: .topLeft, crop: crop)
        #expect(flippedLens.x >= crop.x)
        #expect(flippedLens.y >= crop.y)
        #expect(flippedLens.x > cornerSrc.right)

        let ctx = try #require(Renderer.makeContext(width: 200, height: 200))
        ctx.setFillColor(VColor.white.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        ctx.setFillColor(VColor.green.cgColor())
        ctx.fill(CGRect(x: 20, y: 20, width: 20, height: 20))
        let img = try #require(ctx.makeImage())

        var mag = Shape(tool: .magnifier, area: VRect(x: 20, y: 20, width: 20, height: 20), color: .red, thickness: 2, style: Style(rounded: true))
        mag.setLensRect(VRect(x: 100, y: 100, width: 60, height: 60))
        let surf = try renderSurface(source: img, scene: Scene(crop: VRect(x: 0, y: 0, width: 200, height: 200), shapes: [mag]))
        #expect(surf.pixel(at: 130, 130) == .green)
    }

    @Test func backdropPaddingRoundedCornersAndShadow() throws {
        let base = try makeSolidImage(width: 100, height: 80, color: .white)
        let backdrop = Shape(tool: .backdrop, color: .backdropDefault, thickness: 5, style: Style(rounded: true, shadow: true))
        let out = try #require(Renderer.renderScene(source: base, scene: Scene(crop: VRect(x: 0, y: 0, width: 100, height: 80), shapes: [backdrop])))

        #expect(out.width == 200)
        #expect(out.height == 180)

        let surf = try #require(PixelSurface(image: out))
        #expect(surf.pixel(at: 2, 2) == .backdropDefault)
        #expect(surf.pixel(at: 100, 90) == .white)
        #expect(surf.pixel(at: 50, 50) != .white)
        let under = try #require(surf.pixel(at: 100, 132))
        #expect(Int(under.b) < Int(VColor.backdropDefault.b))
    }

    @Test func rulerProbeHorizontalVerticalAndTolerance() throws {
        let ctx = try #require(Renderer.makeContext(width: 100, height: 80))
        ctx.setFillColor(VColor.black.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
        ctx.setFillColor(VColor(r: 100, g: 120, b: 140).cgColor())
        ctx.fill(CGRect(x: 20, y: 15, width: 50, height: 30))
        ctx.setFillColor(VColor(r: 108, g: 120, b: 140).cgColor())
        ctx.fill(CGRect(x: 40, y: 15, width: 10, height: 30))

        let img = try #require(ctx.makeImage())
        let surf = try #require(PixelSurface(image: img))

        #expect(RulerMath.measureRun(in: surf, at: 30, 30, probe: .horizontal) == VRect(x: 20, y: 30, width: 50, height: 0))
        #expect(RulerMath.measureRun(in: surf, at: 30, 30, probe: .vertical) == VRect(x: 30, y: 15, width: 0, height: 30))
        #expect(RulerMath.measureRun(in: surf, at: 30, 30, probe: .right) == VRect(x: 30, y: 30, width: 40, height: 0))
        #expect(RulerMath.measureRun(in: surf, at: 30, 30, probe: .left) == VRect(x: 20, y: 30, width: 10, height: 0))
    }

    @Test func guidesSnappingAndResizeSideConstraint() {
        let target = VRect(x: 100, y: 50, width: 80, height: 60)
        let moving = VRect(x: 103, y: 200, width: 40, height: 40)
        let snapped = Guides.snapped(area: moving, others: [target], reach: 5)
        #expect(snapped.x == 100)
        #expect(snapped.y == 200)

        let lines = Guides.lines(for: snapped, others: [target])
        #expect(lines.count == 1)
        #expect(lines[0].isVertical)
        #expect(lines[0].position == 100)
        #expect(lines[0].start == 50)
        #expect(lines[0].end == 240)

        let stretch = Guides.snappedStretch(original: VRect(x: 120, y: 200, width: 50, height: 40), grab: .right, dx: 8, dy: 0, others: [target], reach: 5)
        #expect(stretch.rect.x == 120)
        #expect(stretch.rect.right == 180)
    }

    @Test func counterAutoRenumbering() {
        let c1 = Shape(tool: .counter, area: VRect(x: 10, y: 10, width: 48, height: 48), points: [VPoint(34, 34), VPoint(58, 58)])
        let c2 = Shape(tool: .counter, area: VRect(x: 80, y: 10, width: 48, height: 48), points: [VPoint(104, 34), VPoint(128, 58)])
        let c3 = Shape(tool: .counter, area: VRect(x: 150, y: 10, width: 48, height: 48), points: [VPoint(174, 34), VPoint(198, 58)])
        var scene = Scene(crop: VRect(x: 0, y: 0, width: 300, height: 100), shapes: [c1, c2, c3])

        #expect(scene.counterNumber(at: 0) == 1)
        #expect(scene.counterNumber(at: 1) == 2)
        #expect(scene.counterNumber(at: 2) == 3)

        scene.shapes.remove(at: 1)
        #expect(scene.counterNumber(at: 0) == 1)
        #expect(scene.counterNumber(at: 1) == 2)
    }
}
