import Foundation
import CoreGraphics
import AppKit

// MARK: - Complete Editor UI & Overlay Renderer (Pure CoreGraphics, Top-Down Coordinates)

public enum EditorChromeRenderer {
    // MARK: 1. Canvas & Visible Image Slice (Zero-Copy Zoom Blit)

    public static func drawCanvasAndImage(state: EditorState, in ctx: CGContext) {
        let totalW = state.canvasWidth
        let totalH = EditorConstants.toolbarHeight + state.canvasHeight

        ctx.setFillColor(ThemeColors.canvas.cgColor())
        ctx.fill(CGRect(x: 0, y: EditorConstants.toolbarHeight, width: totalW, height: state.canvasHeight))

        // Clip below toolbar so zoomed image never spills over toolbar
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: EditorConstants.toolbarHeight, width: totalW, height: state.canvasHeight))

        // Drop shadow behind image
        Renderer.drawPanelShadow(state.view, radius: 0, in: ctx)

        // Blit only the visible slice of currentImage (avoid allocating huge scaled surface at 8x zoom!)
        let img = state.currentImage
        let visRect = state.view.overlap(VRect(x: 0, y: EditorConstants.toolbarHeight, width: totalW, height: state.canvasHeight))
        if !visRect.isEmpty {
            let s = max(state.scale, 0.0001)
            let sx0 = max(0, Int(floor(Double(visRect.x - state.view.x) / s)))
            let sy0 = max(0, Int(floor(Double(visRect.y - state.view.y) / s)))
            let sx1 = min(img.width, Int(ceil(Double(visRect.right - state.view.x) / s)))
            let sy1 = min(img.height, Int(ceil(Double(visRect.bottom - state.view.y) / s)))
            let sw = sx1 - sx0
            let sh = sy1 - sy0
            if sw > 0 && sh > 0 {
                let srcSlice: CGImage?
                if sx0 == 0 && sy0 == 0 && sw == img.width && sh == img.height {
                    srcSlice = img
                } else {
                    srcSlice = img.cropping(to: CGRect(x: sx0, y: sy0, width: sw, height: sh))
                }
                if let slice = srcSlice {
                    let dx = Double(state.view.x) + Double(sx0) * s
                    let dy = Double(state.view.y) + Double(sy0) * s
                    let dw = Double(sw) * s
                    let dh = Double(sh) * s
                    let interp: CGInterpolationQuality = (state.scale >= 1.0) ? .none : .high
                    Renderer.drawImageTopDown(
                        slice,
                        in: CGRect(x: dx, y: dy, width: dw, height: dh),
                        ctx: ctx,
                        interpolation: interp
                    )
                }
            }
        }
        ctx.restoreGState()
        _ = totalH
    }

    // MARK: 2. Toolbar (Actions, 13 Tools, Snap, Message, Size & Zoom Blocks)

    public static func drawToolbar(state: EditorState, in ctx: CGContext) {
        let w = state.canvasWidth
        let h = EditorConstants.toolbarHeight

        ctx.saveGState()
        ctx.setFillColor(ThemeColors.toolbar.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Actions
        for action in ToolbarAction.allCases {
            let rect = EditorLayout.actionRect(index: action.rawValue)
            let hovered = (state.hoveredAction == action)
            if hovered {
                Renderer.drawRoundedFace(rect, fill: ThemeColors.toolbarActive, in: ctx)
            }
            let iconColor = hovered ? ThemeColors.toolbarIconActive : ThemeColors.toolbarIcon
            drawToolbarIcon(named: action.iconName, in: rect, color: iconColor, ctx: ctx)
        }

        // Separator 1
        drawSeparator(x: EditorLayout.separator1X, in: ctx)

        // Tools
        for tool in Tool.allCases {
            let rect = EditorLayout.toolRect(index: tool.rawValue)
            let active = (state.tool == tool)
            let hovered = (state.hoveredTool == tool)
            if active {
                Renderer.drawRoundedFace(rect, fill: ThemeColors.toolbarActive, in: ctx)
            } else if hovered {
                Renderer.drawRoundedFace(rect, fill: ThemeColors.buttonFace, in: ctx)
            }
            let iconColor = (active || hovered) ? ThemeColors.toolbarIconActive : ThemeColors.toolbarIcon
            drawToolbarIcon(named: tool.iconName, in: rect, color: iconColor, ctx: ctx)
        }

        // Separator 2
        drawSeparator(x: EditorLayout.separator2X, in: ctx)

        // Snap toggle button
        let snapRect = EditorLayout.snapButtonRect
        if state.config.snapEdges {
            Renderer.drawRoundedFace(snapRect, fill: ThemeColors.toolbarActive, in: ctx)
        } else if state.hoveredSnap {
            Renderer.drawRoundedFace(snapRect, fill: ThemeColors.buttonFace, in: ctx)
        }
        let snapIconColor = (state.config.snapEdges || state.hoveredSnap) ? ThemeColors.toolbarIconActive : ThemeColors.toolbarIcon
        drawToolbarIcon(named: "snap", in: snapRect, color: snapIconColor, ctx: ctx)

        // Status / Hover message (truncated with ellipsis before right blocks)
        if let msgRect = EditorLayout.statusMessageRect(width: w) {
            drawSingleLineText(
                state.toolbarMessage(),
                in: CGRect(x: msgRect.x, y: 13, width: msgRect.width, height: 20),
                font: uiFont(size: 13, weight: .regular),
                color: ThemeColors.toolbarText,
                alignment: .left,
                ctx: ctx
            )
        }

        // Right status blocks (Size + Zoom; Picker is painted on top in drawPickerBlock)
        if EditorLayout.hasRightBlocks(width: w) {
            let sizeBlock = EditorLayout.sizeBlockRect(width: w)
            drawSeparator(x: sizeBlock.x - 10, in: ctx)
            drawStatusBlock(
                value: "\(state.currentImage.width)x\(state.currentImage.height)px",
                label: "Tamanho",
                x: sizeBlock.x,
                width: sizeBlock.width,
                ctx: ctx
            )

            let zoomBlock = EditorLayout.zoomBlockRect(width: w)
            drawSeparator(x: zoomBlock.x - 10, in: ctx)
            drawStatusBlock(
                value: "\(Int((state.scale * 100.0).rounded()))%",
                label: "Zoom",
                x: zoomBlock.x,
                width: zoomBlock.width,
                ctx: ctx
            )
        }
        ctx.restoreGState()
    }

    // MARK: 3. Dynamic Color Picker Toolbar Block

    public static func drawPickerBlock(state: EditorState, in ctx: CGContext) {
        let w = state.canvasWidth
        guard EditorLayout.hasRightBlocks(width: w) else { return }
        let block = EditorLayout.pickerBlockRect(width: w)

        ctx.saveGState()
        // Repaint toolbar background behind picker block so dynamic updates don't smudge
        ctx.setFillColor(ThemeColors.toolbar.cgColor())
        ctx.fill(CGRect(x: block.x - 11, y: 0, width: block.width + 11, height: EditorConstants.toolbarHeight))
        drawSeparator(x: block.x - 10, in: ctx)

        // Color disc with 1px gray ring
        let cx = CGFloat(block.x + 10)
        let cy = CGFloat(EditorConstants.toolbarHeight) / 2.0
        ctx.setFillColor(ThemeColors.pickerRing.cgColor())
        ctx.fillEllipse(in: CGRect(x: cx - 10.5, y: cy - 10.5, width: 21, height: 21))
        ctx.setFillColor(state.sampled.cgColor())
        ctx.fillEllipse(in: CGRect(x: cx - 9.5, y: cy - 9.5, width: 19, height: 19))

        let hexStr = ColorPicker.format(state.sampled, index: 0)
        let fmtName = ColorPicker.formatNames[state.colorFormat % ColorPicker.formatNames.count]
        drawStatusBlock(
            value: hexStr,
            label: "Tab copia \(fmtName)",
            x: block.x + 28,
            width: block.width - 28,
            ctx: ctx
        )
        ctx.restoreGState()
    }

    // MARK: 4. Canvas Overlays (Typing, Grabbing, Probe, Dragging, Selection Handles, Guides)

    public static func drawOverlays(state: EditorState, in ctx: CGContext) {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: EditorConstants.toolbarHeight, width: state.canvasWidth, height: state.canvasHeight))

        let vs = state.viewScale()
        let imgBounds = state.view

        if state.typing {
            let preview = Shape(
                tool: .text,
                area: state.typedArea,
                color: state.color,
                thickness: state.thickness,
                style: state.style,
                text: state.typed + "|"
            )
            let clientBox = state.toClient(state.typedArea)
            Renderer.drawText(preview, area: clientBox, thickness: CGFloat(Double(state.thickness) * vs), in: ctx)
            Renderer.drawDragMarker(clientBox, in: ctx)
        } else if state.grabbing, let moved = state.currentGrabbedShape() {
            drawLiveShape(moved, state: state, counterNumber: state.scene.counterNumber(at: state.grabIndex), bounds: imgBounds, in: ctx)
            drawSelectionHandles(for: moved, state: state, in: ctx)
            drawGuides(state.activeGuides, state: state, in: ctx)
        } else if state.probe != .none, let ps = state.probeShape {
            drawLiveShape(ps, state: state, counterNumber: 1, bounds: imgBounds, in: ctx)
        } else if state.dragging {
            drawDragPreview(state: state, bounds: imgBounds, in: ctx)
            drawGuides(state.activeGuides, state: state, in: ctx)
        } else if let sel = state.selectedShape, sel.tool != .backdrop {
            drawSelectionHandles(for: sel, state: state, in: ctx)
        }

        ctx.restoreGState()
    }

    private static func drawLiveShape(_ shape: Shape, state: EditorState, counterNumber: Int, bounds: VRect, in ctx: CGContext) {
        let vs = state.viewScale()
        let cArea = state.toClient(shape.area)
        let cLens = (shape.tool == .magnifier) ? state.toClient(shape.lensRect) : nil
        let scaledThick = CGFloat(Double(shape.thickness) * vs)

        if shape.tool == .blur || shape.tool == .magnifier {
            ctx.saveGState()
            ctx.clip(to: state.view.cgRect)
            drawLivePixelTool(shape, clientArea: cArea, clientLens: cLens, thickness: scaledThick, state: state, in: ctx)
            ctx.restoreGState()
            return
        }

        Renderer.drawShape(
            shape,
            area: cArea,
            lensArea: cLens,
            thickness: scaledThick,
            counterNumber: counterNumber,
            bounds: bounds,
            backingImage: nil,
            in: ctx
        )
    }

    private static func drawLivePixelTool(_ mark: Shape, clientArea: VRect, clientLens: VRect?, thickness: CGFloat, state: EditorState, in ctx: CGContext) {
        let img = state.currentImage
        let s = max(state.scale, 0.0001)
        let margin = state.scene.margin
        let f = state.scene.factor
        let srcImgRect = VRect(
            x: Int((Double(mark.area.x - state.scene.crop.x + margin) * f).rounded()),
            y: Int((Double(mark.area.y - state.scene.crop.y + margin) * f).rounded()),
            width: max(Int((Double(mark.area.width) * f).rounded()), 1),
            height: max(Int((Double(mark.area.height) * f).rounded()), 1)
        ).overlap(VRect(x: 0, y: 0, width: img.width, height: img.height))
        guard !srcImgRect.isEmpty, let piece = img.cropping(to: srcImgRect.cgRect) else { return }

        if mark.tool == .blur {
            let cols: Int
            let rows: Int
            if mark.style.erase {
                cols = 1; rows = 1
            } else {
                let block = max(mark.thickness * EditorConstants.blurGrain, 2)
                cols = max(mark.area.width / block, 1)
                rows = max(mark.area.height / block, 1)
            }
            if let tiny = Renderer.makeAveragedMosaicImage(from: piece, cols: cols, rows: rows) {
                Renderer.drawImageTopDown(tiny, in: clientArea.cgRect, ctx: ctx, interpolation: .none)
            }
            return
        }

        if mark.tool == .magnifier, let lens = clientLens {
            guard clientArea.width >= 1, clientArea.height >= 1, lens.width >= 1, lens.height >= 1 else { return }
            let corner = Renderer.markCorner(mark: mark, thickness: thickness)
            let srcPath: CGPath = mark.style.rounded
                ? CGPath(ellipseIn: clientArea.cgRect, transform: nil)
                : Renderer.roundedRectPath(clientArea.cgRect, radius: corner)
            let lensPath: CGPath = mark.style.rounded
                ? CGPath(ellipseIn: lens.cgRect, transform: nil)
                : CGPath(rect: lens.cgRect, transform: nil)

            ctx.saveGState()
            let clipPath = CGMutablePath()
            clipPath.addRect(CGRect(x: -10000, y: -10000, width: 30000, height: 30000))
            clipPath.addPath(srcPath)
            clipPath.addPath(lensPath)
            ctx.addPath(clipPath)
            ctx.clip(using: .evenOdd)
            ctx.setStrokeColor(mark.color.cgColor())
            ctx.setLineWidth(max(thickness, 0.5))
            ctx.setLineCap(.round)
            ctx.move(to: clientArea.center.cgPoint)
            ctx.addLine(to: lens.center.cgPoint)
            ctx.strokePath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(lensPath)
            ctx.clip()
            Renderer.drawImageTopDown(piece, in: lens.cgRect, ctx: ctx, interpolation: .none)
            ctx.restoreGState()

            if mark.style.rounded {
                let o = Shape(tool: .oval, area: lens, color: mark.color, thickness: mark.thickness)
                Renderer.drawOval(o, area: lens, thickness: thickness, in: ctx)
                Renderer.drawOval(o, area: clientArea, thickness: thickness, in: ctx)
            } else {
                let r = Shape(tool: .rectangle, area: lens, color: mark.color, thickness: mark.thickness, style: Style(rounded: true))
                Renderer.drawRectangle(r, area: lens, thickness: thickness, in: ctx)
                Renderer.drawRectangle(r, area: clientArea, thickness: thickness, in: ctx)
            }
        }
        _ = s
    }

    private static func drawDragPreview(state: EditorState, bounds: VRect, in ctx: CGContext) {
        if state.tool == .select || state.tool == .text {
            let box = VRect.from(p1: state.dragOrigin, p2: state.dragCursor)
            Renderer.drawDragMarker(box, in: ctx)
            return
        }

        if state.tool.isStrokeTool {
            let pts = state.strokeTrail
            guard !pts.isEmpty else { return }
            let box = VRect.bounds(of: pts)
            let dummy = Shape(tool: state.tool, area: box, color: state.color, thickness: state.thickness, style: state.style, points: pts)
            let alpha: UInt8 = (state.tool == .highlighter) ? EditorConstants.highlightAlpha : 255
            ctx.saveGState()
            ctx.clip(to: state.view.cgRect)
            Renderer.drawStroke(dummy, area: box, thickness: CGFloat(Double(state.thickness) * state.viewScale()), alpha: alpha, in: ctx)
            ctx.restoreGState()
            return
        }

        if state.tool == .counter {
            let center = state.toSourcePoint(state.dragOrigin)
            let r = Int(SelectionMath.counterRadius(thickness: Double(state.thickness)))
            let aimRaw = state.toSourcePoint(state.dragCursor)
            let dx = aimRaw.x - center.x
            let dy = aimRaw.y - center.y
            let aim = (dx * dx + dy * dy > r * r) ? aimRaw : VPoint(center.x + r, center.y + r)
            let preview = Shape(
                tool: .counter,
                area: SelectionMath.counterBox(center: center, thickness: state.thickness),
                color: state.color,
                thickness: state.thickness,
                style: state.style,
                points: [center, aim]
            )
            drawLiveShape(preview, state: state, counterNumber: state.scene.nextCounterNumber, bounds: bounds, in: ctx)
            return
        }

        let (srcArea, corner) = state.currentDragCaptureArea()
        guard SelectionMath.isPreviewable(srcArea, tool: state.tool) else { return }
        var preview = Shape(
            tool: state.tool,
            area: srcArea,
            color: state.color,
            thickness: state.thickness,
            style: state.style,
            origin: corner
        )
        if state.tool == .magnifier {
            let lens = MagnifierMath.lensWithin(area: srcArea, origin: corner, crop: state.scene.crop)
            preview.setLensRect(lens)
        }
        drawLiveShape(preview, state: state, counterNumber: 1, bounds: bounds, in: ctx)
    }

    private static func drawSelectionHandles(for shape: Shape, state: EditorState, in ctx: CGContext) {
        let cArea = state.toClient(shape.area)
        if shape.tool.isDiagonalTool {
            let dummy = Shape(tool: shape.tool, area: cArea, origin: shape.origin)
            let (from, to) = dummy.lineEnds()
            Renderer.drawHandle(at: from, in: ctx)
            Renderer.drawHandle(at: to, in: ctx)
            return
        }

        if shape.tool == .counter {
            Renderer.drawSelectionFrame(cArea, in: ctx)
            if shape.style.tip != .none {
                let r = SelectionMath.counterRadius(thickness: Double(shape.thickness) * state.viewScale())
                let tipPt = SelectionMath.tipHandlePoint(center: cArea.center, radius: r, angle: SelectionMath.tipAngle(of: shape))
                Renderer.drawHandle(at: tipPt, in: ctx)
            }
            return
        }

        if shape.tool == .magnifier {
            let cLens = state.toClient(shape.lensRect)
            Renderer.drawSelectionFrame(cArea, in: ctx)
            for h in Grab.boxHandles {
                Renderer.drawHandle(at: SelectionMath.handleRect(of: cArea, grab: h).center, in: ctx)
            }
            Renderer.drawSelectionFrame(cLens, in: ctx)
            for h in Grab.boxHandles {
                Renderer.drawHandle(at: SelectionMath.handleRect(of: cLens, grab: h).center, in: ctx)
            }
            return
        }

        Renderer.drawSelectionFrame(cArea, in: ctx)
        for h in Grab.boxHandles {
            Renderer.drawHandle(at: SelectionMath.handleRect(of: cArea, grab: h).center, in: ctx)
        }
    }

    private static func drawGuides(_ guides: [GuideLine], state: EditorState, in ctx: CGContext) {
        guard !guides.isEmpty else { return }
        ctx.saveGState()
        ctx.clip(to: state.view.cgRect)
        ctx.setStrokeColor(ThemeColors.guide.cgColor())
        ctx.setLineWidth(1.0)
        ctx.setLineDash(phase: 0, lengths: [4, 4])
        for g in guides {
            if g.isVertical {
                let p1 = state.toClientPoint(VPoint(g.position, g.start))
                let p2 = state.toClientPoint(VPoint(g.position, g.end))
                ctx.move(to: CGPoint(x: CGFloat(p1.x) + 0.5, y: CGFloat(p1.y)))
                ctx.addLine(to: CGPoint(x: CGFloat(p2.x) + 0.5, y: CGFloat(p2.y)))
            } else {
                let p1 = state.toClientPoint(VPoint(g.start, g.position))
                let p2 = state.toClientPoint(VPoint(g.end, g.position))
                ctx.move(to: CGPoint(x: CGFloat(p1.x), y: CGFloat(p1.y) + 0.5))
                ctx.addLine(to: CGPoint(x: CGFloat(p2.x), y: CGFloat(p2.y) + 0.5))
            }
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: 5. Floating Panels (Options, Palette, Resize, Zoom, Ruler Help)

    public static func drawPanels(state: EditorState, in ctx: CGContext) {
        if state.showsOptionsPanel {
            drawOptionsPanel(state: state, in: ctx)
        }
        if state.paletteOpen {
            drawColorPalette(state: state, in: ctx)
        }
        switch state.popover {
        case .resize:
            drawResizePanel(state: state, in: ctx)
        case .zoom:
            drawZoomPanel(state: state, in: ctx)
        case .rulerHelp:
            drawRulerHelp(state: state, in: ctx)
        case .none:
            break
        }
    }

    private static func drawOptionsPanel(state: EditorState, in ctx: CGContext) {
        let oTool = state.optionsTool
        let panel = EditorLayout.optionsRect(for: oTool, canvasWidth: state.canvasWidth)
        Renderer.drawPanel(panel, fill: ThemeColors.options, in: ctx)

        // Color swatch
        if let sw = EditorLayout.swatchRect(for: oTool, canvasWidth: state.canvasWidth) {
            Renderer.drawRoundedFace(sw, fill: state.currentColor, radius: 6, in: ctx)
            ctx.saveGState()
            ctx.setStrokeColor(ThemeColors.panelBorder.cgColor())
            ctx.setLineWidth(1.0)
            ctx.addPath(Renderer.roundedRectPath(sw.cgRect.insetBy(dx: 0.5, dy: 0.5), radius: 6, maxRatio: 0.5))
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Tapered wedge thickness slider
        let track = EditorLayout.sliderTrackRect(for: oTool, canvasWidth: state.canvasWidth)
        let leftX = CGFloat(track.x + 8)
        let rightX = CGFloat(track.right - 8)
        let midY = CGFloat(track.y) + CGFloat(track.height) / 2.0

        ctx.saveGState()
        ctx.setFillColor(ThemeColors.wedge.cgColor())
        let wedge: [CGPoint] = [
            CGPoint(x: leftX, y: midY - 1.0),
            CGPoint(x: rightX, y: midY - 8.0),
            CGPoint(x: rightX, y: midY + 8.0),
            CGPoint(x: leftX, y: midY + 1.0)
        ]
        ctx.addLines(between: wedge)
        ctx.closePath()
        ctx.fillPath()

        let knobX = CGFloat(EditorLayout.knobCenterX(thickness: state.currentThickness, track: track))
        ctx.setFillColor(ThemeColors.knobBorder.cgColor())
        ctx.fillEllipse(in: CGRect(x: knobX - 8, y: midY - 8, width: 16, height: 16))
        ctx.setFillColor(ThemeColors.knob.cgColor())
        ctx.fillEllipse(in: CGRect(x: knobX - 7, y: midY - 7, width: 14, height: 14))
        ctx.restoreGState()

        // Style buttons
        let curStyle = state.currentStyle
        for (slot, rect) in EditorLayout.styleButtonRects(for: oTool, canvasWidth: state.canvasWidth) {
            let def = StyleCatalog.buttons[slot]
            let isActive = curStyle.matches(def.value, fields: def.reads)
            if isActive {
                Renderer.drawRoundedFace(rect, fill: ThemeColors.toolbarActive, in: ctx)
            }
            let fg = isActive ? ThemeColors.styleIconActive : ThemeColors.styleIcon
            drawStyleSample(slot: slot, tool: oTool, in: rect, color: fg, ctx: ctx)
        }
    }

    private static func drawStyleSample(slot: Int, tool: Tool, in box: VRect, color: VColor, ctx: CGContext) {
        let sample = box.inset(dx: 6, dy: 8)
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor())
        ctx.setFillColor(color.cgColor())
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch slot {
        case 0: // Rounded corners
            ctx.addPath(Renderer.roundedRectPath(sample.cgRect, radius: 4, maxRatio: 0.5))
            ctx.strokePath()
        case 1: // Sharp corners
            ctx.stroke(sample.cgRect)
        case 2: // Outline only
            if tool == .oval {
                ctx.strokeEllipse(in: sample.cgRect)
            } else {
                ctx.stroke(sample.cgRect)
            }
        case 3: // Translucent fill
            ctx.setFillColor(color.cgColor(alphaByte: 90))
            if tool == .oval {
                ctx.fillEllipse(in: sample.cgRect)
                ctx.strokeEllipse(in: sample.cgRect)
            } else {
                ctx.fill(sample.cgRect)
                ctx.stroke(sample.cgRect)
            }
        case 18: // Opaque fill
            if tool == .oval {
                ctx.fillEllipse(in: sample.cgRect)
            } else {
                ctx.fill(sample.cgRect)
            }
        case 4: // Solid line
            ctx.move(to: CGPoint(x: sample.x, y: sample.midY))
            ctx.addLine(to: CGPoint(x: sample.right, y: sample.midY))
            ctx.strokePath()
        case 5: // Dotted line
            ctx.setLineDash(phase: 0, lengths: [0.01, 4.0])
            ctx.move(to: CGPoint(x: sample.x, y: sample.midY))
            ctx.addLine(to: CGPoint(x: sample.right, y: sample.midY))
            ctx.strokePath()
        case 6, 7, 8, 9: // Arrow heads
            let head: Head = (slot == 6) ? .block : (slot == 7) ? .tapered : (slot == 8) ? .simple : .double
            let dummy = Shape(tool: .arrow, area: sample, color: color, thickness: 2, style: Style(head: head), origin: .bottomLeft)
            Renderer.drawArrow(dummy, area: sample, thickness: 1.8, in: ctx)
        case 10: // Text balloon
            ctx.addPath(Renderer.roundedRectPath(sample.cgRect, radius: 3, maxRatio: 0.5))
            ctx.fillPath()
            drawSingleLineText("T", in: box.cgRect.offsetBy(dx: 0, dy: 6), font: uiFont(size: 12, weight: .bold), color: ThemeColors.options, alignment: .center, ctx: ctx)
        case 11: // Plain text
            drawSingleLineText("T", in: box.cgRect.offsetBy(dx: 0, dy: 6), font: uiFont(size: 13, weight: .bold), color: color, alignment: .center, ctx: ctx)
        case 12: // Mosaic blur (checker grid)
            let cell = 4
            for r in 0..<3 {
                for c in 0..<4 {
                    let alpha: UInt8 = ((r + c) % 2 == 0) ? 230 : 90
                    ctx.setFillColor(color.cgColor(alphaByte: alpha))
                    ctx.fill(CGRect(x: sample.x + c * cell + 1, y: sample.y + r * cell + 1, width: cell, height: cell))
                }
            }
        case 13: // Average erase (solid block)
            ctx.setFillColor(color.cgColor(alphaByte: 180))
            ctx.addPath(Renderer.roundedRectPath(sample.cgRect, radius: 2, maxRatio: 0.5))
            ctx.fillPath()
        case 14: // Rect magnifier
            ctx.addPath(Renderer.roundedRectPath(sample.cgRect, radius: 2, maxRatio: 0.5))
            ctx.strokePath()
        case 15: // Round magnifier
            let sq = VRect(x: box.midX - 7, y: box.midY - 7, width: 14, height: 14)
            ctx.strokeEllipse(in: sq.cgRect)
        case 16: // With shadow
            ctx.setFillColor(color.cgColor(alphaByte: 80))
            ctx.fill(sample.offset(dx: 2, dy: 2).cgRect)
            ctx.setFillColor(color.cgColor())
            ctx.fill(sample.offset(dx: -1, dy: -1).cgRect)
        case 17: // Without shadow
            ctx.stroke(sample.cgRect)
        case 19, 20, 21: // Counter balloon shapes
            let tip: Tip = (slot == 19) ? .none : (slot == 20) ? .thin : .thick
            let cx = Double(box.midX), cy = Double(box.midY), r = 6.0
            let angle = Double.pi / 4.0
            if tip == .thin {
                ctx.addLines(between: [
                    CGPoint(x: cx + cos(angle - 0.45) * r * 0.8, y: cy + sin(angle - 0.45) * r * 0.8),
                    CGPoint(x: cx + cos(angle) * r * 1.5, y: cy + sin(angle) * r * 1.5),
                    CGPoint(x: cx + cos(angle + 0.45) * r * 0.8, y: cy + sin(angle + 0.45) * r * 0.8)
                ])
                ctx.closePath(); ctx.fillPath()
            } else if tip == .thick {
                ctx.addLines(between: [
                    CGPoint(x: cx, y: cy),
                    CGPoint(x: cx + cos(angle - .pi / 4) * r, y: cy + sin(angle - .pi / 4) * r),
                    CGPoint(x: cx + cos(angle) * r * sqrt(2.0), y: cy + sin(angle) * r * sqrt(2.0)),
                    CGPoint(x: cx + cos(angle + .pi / 4) * r, y: cy + sin(angle + .pi / 4) * r)
                ])
                ctx.closePath(); ctx.fillPath()
            }
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        default:
            break
        }
        ctx.restoreGState()
    }

    private static func drawColorPalette(state: EditorState, in ctx: CGContext) {
        let pal = EditorLayout.paletteRect(for: state.optionsTool, canvasWidth: state.canvasWidth)
        Renderer.drawPanel(pal, fill: ThemeColors.palette, in: ctx)

        let active = state.currentColor
        for (i, color) in ColorPicker.quickColors.enumerated() {
            let cell = EditorLayout.paletteCellRect(index: i, palette: pal)
            if color == active {
                Renderer.drawRoundedFace(cell.grown(by: 2), fill: ThemeColors.paletteRing, radius: 8, in: ctx)
            }
            Renderer.drawRoundedFace(cell, fill: color, radius: 6, in: ctx)
        }

        let custom = EditorLayout.paletteCustomButtonRect(palette: pal)
        Renderer.drawRoundedFace(custom, fill: ThemeColors.buttonFace, radius: 6, in: ctx)
        drawSingleLineText(
            "Personalizada",
            in: CGRect(x: custom.x, y: custom.y + 5, width: custom.width, height: 18),
            font: uiFont(size: 12.5, weight: .regular),
            color: ThemeColors.toolbarText,
            alignment: .center,
            ctx: ctx
        )
    }

    private static func drawResizePanel(state: EditorState, in ctx: CGContext) {
        let panel = EditorLayout.resizePanelRect(canvasWidth: state.canvasWidth)
        Renderer.drawPanel(panel, fill: ThemeColors.options, in: ctx)
        drawSingleLineText(
            "Redimensionar a imagem",
            in: CGRect(x: panel.x + EditorConstants.resizePadding, y: panel.y + 9, width: panel.width - 24, height: 20),
            font: uiFont(size: 13, weight: .regular),
            color: ThemeColors.toolbarText,
            alignment: .left,
            ctx: ctx
        )

        for (i, label) in EditorConstants.resizeLabels.enumerated() {
            let btn = EditorLayout.resizeButtonRect(index: i, panel: panel)
            let isActive = abs(state.scene.factor - EditorConstants.resizeFactors[i]) < 0.0001
            Renderer.drawRoundedFace(btn, fill: isActive ? ThemeColors.toolbarActive : ThemeColors.buttonFace, in: ctx)
            drawSingleLineText(
                label,
                in: CGRect(x: btn.x, y: btn.y + 7, width: btn.width, height: 18),
                font: uiFont(size: 13, weight: .regular),
                color: isActive ? ThemeColors.styleIconActive : ThemeColors.styleIcon,
                alignment: .center,
                ctx: ctx
            )
        }
    }

    private static func drawZoomPanel(state: EditorState, in ctx: CGContext) {
        let panel = EditorLayout.zoomPanelRect(canvasWidth: state.canvasWidth)
        Renderer.drawPanel(panel, fill: ThemeColors.options, in: ctx)

        let minus = EditorLayout.zoomMinusRect(panel: panel)
        let plus = EditorLayout.zoomPlusRect(panel: panel)
        Renderer.drawRoundedFace(minus, fill: ThemeColors.buttonFace, in: ctx)
        Renderer.drawRoundedFace(plus, fill: ThemeColors.buttonFace, in: ctx)

        drawSingleLineText("−", in: CGRect(x: minus.x, y: minus.y + 7, width: minus.width, height: 22), font: uiFont(size: 16, weight: .medium), color: ThemeColors.styleIconActive, alignment: .center, ctx: ctx)
        drawSingleLineText("+", in: CGRect(x: plus.x, y: plus.y + 7, width: plus.width, height: 22), font: uiFont(size: 16, weight: .medium), color: ThemeColors.styleIconActive, alignment: .center, ctx: ctx)

        let pct = "\(Int((state.scale * 100.0).rounded()))%"
        drawSingleLineText(
            pct,
            in: CGRect(x: minus.right, y: minus.y + 8, width: plus.x - minus.right, height: 20),
            font: uiFont(size: 14, weight: .medium),
            color: ThemeColors.toolbarText,
            alignment: .center,
            ctx: ctx
        )

        let lines = [
            "Cmd +  e  Cmd −   aproximam e afastam",
            "Cmd 0   a imagem inteira  ·  Cmd 1   tamanho real",
            "Cmd 2   aproxima a marcação escolhida",
            "\(state.config.zoom.displayName) aproxima  ·  botão direito arrasta"
        ]
        var y = minus.bottom + 12
        for line in lines {
            drawSingleLineText(
                line,
                in: CGRect(x: panel.x + 12, y: y, width: panel.width - 24, height: 18),
                font: uiFont(size: 12, weight: .regular),
                color: ThemeColors.toolbarDimText,
                alignment: .left,
                ctx: ctx
            )
            y += EditorConstants.zoomLineHeight
        }
    }

    private static func drawRulerHelp(state: EditorState, in ctx: CGContext) {
        let box = EditorLayout.rulerHelpRect(canvasWidth: state.canvasWidth)
        Renderer.drawPanel(box, fill: ThemeColors.options, in: ctx)
        drawSingleLineText(
            "Use o teclado",
            in: CGRect(x: box.x + 12, y: box.y + 10, width: box.width - 24, height: 20),
            font: uiFont(size: 13.5, weight: .semibold),
            color: ThemeColors.toolbarIconActive,
            alignment: .left,
            ctx: ctx
        )
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [
            .font: uiFont(size: 12.5, weight: .regular),
            .foregroundColor: NSColor(cgColor: ThemeColors.toolbarText.cgColor()) ?? .lightGray,
            .paragraphStyle: para
        ]
        let body = NSAttributedString(
            string: "Segure 1, 2 ou uma seta para medir. Clique para adicionar; solte a tecla para cancelar.",
            attributes: attrs
        )
        Renderer.drawAttributedString(
            body,
            in: CGRect(x: box.x + 12, y: box.y + 34, width: box.width - 24, height: 44),
            ctx: ctx
        )
    }

    // MARK: Shared Helpers

    private static func drawSeparator(x: Int, in ctx: CGContext) {
        ctx.setFillColor(ThemeColors.toolbarSeparator.cgColor())
        ctx.fill(CGRect(x: x, y: 10, width: 1, height: EditorConstants.toolbarHeight - 20))
    }

    private static func drawToolbarIcon(named name: String, in buttonRect: VRect, color: VColor, ctx: CGContext) {
        guard let icon = IconBank.shared.icon(named: name) else { return }
        let offset = (buttonRect.width - EditorConstants.iconSize) / 2
        icon.draw(
            in: ctx,
            at: CGPoint(x: buttonRect.x + offset, y: buttonRect.y + offset),
            size: CGFloat(EditorConstants.iconSize),
            color: color
        )
    }

    private static func drawStatusBlock(value: String, label: String, x: Int, width: Int, ctx: CGContext) {
        drawSingleLineText(
            value,
            in: CGRect(x: x, y: 5, width: width, height: 18),
            font: uiFont(size: 12.5, weight: .medium),
            color: ThemeColors.toolbarText,
            alignment: .left,
            ctx: ctx
        )
        drawSingleLineText(
            label,
            in: CGRect(x: x, y: 23, width: width, height: 16),
            font: uiFont(size: 11, weight: .regular),
            color: ThemeColors.toolbarDimText,
            alignment: .left,
            ctx: ctx
        )
    }

    private static func uiFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    private static func drawSingleLineText(
        _ text: String,
        in rect: CGRect,
        font: NSFont,
        color: VColor,
        alignment: NSTextAlignment,
        ctx: CGContext
    ) {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        para.alignment = alignment
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: color.cgColor()) ?? .white,
            .paragraphStyle: para
        ]
        Renderer.drawAttributedString(NSAttributedString(string: text, attributes: attrs), in: rect, ctx: ctx)
    }
}
