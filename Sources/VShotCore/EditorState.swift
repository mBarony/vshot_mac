import Foundation
import CoreGraphics
import AppKit

// MARK: - Cursor Semantics

public enum EditorCursor: Equatable, Sendable {
    case arrow
    case crosshair
    case iBeam
    case openHand
    case closedHand
    case move
    case resizeNS
    case resizeEW
    case resizeNWSE
    case resizeNESW

    public static func forGrab(_ grab: Grab) -> EditorCursor {
        switch grab {
        case .body, .tip, .lineStart, .lineEnd:
            return .move
        case .topLeft, .bottomRight:
            return .resizeNWSE
        case .topRight, .bottomLeft:
            return .resizeNESW
        case .top, .bottom:
            return .resizeNS
        case .left, .right:
            return .resizeEW
        case .none:
            return .arrow
        }
    }
}

public enum EditorOutcome: Equatable, Sendable {
    case none
    case requestCopy
    case requestSave
    case requestClose
    case requestColorPanel
    case copiedColor(String)
}

// MARK: - Complete Platform-Independent Editor State Machine

public final class EditorState {
    public let source: CGImage
    public var config: Config

    public var scene: Scene
    public var past: [Scene] = []
    public var future: [Scene] = []
    private var discardedFuture: [Scene]? = nil

    public var currentImage: CGImage
    public var currentSurface: PixelSurface?

    // Window / Canvas geometry
    public var canvasWidth: Int
    public var canvasHeight: Int
    public var view: VRect = VRect()
    public var scale: Double = 1.0
    public var zoom: Double = 1.0
    public var panX: Int = 0
    public var panY: Int = 0

    // Zoom anchor cache (prevents edge-clamping drift across consecutive wheel ticks)
    private var zoomAnchor: VPoint? = nil
    private var zoomFocusX: Double = 0
    private var zoomFocusY: Double = 0

    // Tool & drawing defaults
    public var tool: Tool = .select
    public var selected: Int = -1
    public var color: VColor = .red
    public var thickness: Int = 3
    public var style: Style = Style()
    public var status: String = ""

    // Hover & Popovers
    public var hoveredAction: ToolbarAction? = nil
    public var hoveredTool: Tool? = nil
    public var hoveredSnap: Bool = false
    public var hoverMuted: Bool = false
    public var paletteOpen: Bool = false
    public var popover: Popover = .none

    // Eyedropper
    public var sampled: VColor = .black
    public var colorFormat: Int = 0
    public var lastCursor: VPoint = VPoint(-1, -1)

    // Gesture state
    public var dragging: Bool = false
    public var dragOrigin: VPoint = VPoint()
    public var dragCursor: VPoint = VPoint()
    public var shiftHeld: Bool = false
    public var strokeTrail: [VPoint] = []

    // Grab (move / stretch / endpoint / tip) state
    public var grab: Grab = .none
    public var grabLens: Bool = false
    public var grabbed: Shape? = nil
    public var grabIndex: Int = -1
    public var grabStart: VPoint = VPoint()
    public var activeGuides: [GuideLine] = []

    // Slider & Pan state
    public var sliding: Bool = false
    private var slideRecorded: Bool = false
    public var panning: Bool = false
    private var panStart: VPoint = VPoint()
    private var panOriginX: Int = 0
    private var panOriginY: Int = 0

    // Text live typing state
    public var typing: Bool = false
    public var typed: String = ""
    public var typedArea: VRect = VRect()
    public var typedAt: Int = -1
    private var beforeRewrite: (color: VColor, thickness: Int, style: Style)? = nil
    private var rewriteFuture: [Scene]? = nil

    // Ruler keyboard probe state
    public var probe: Probe = .none
    public var probeShape: Shape? = nil

    // Dirty invalidation flags
    public var canvasReady: Bool = false
    public var backgroundReady: Bool = false
    public var pickerDirtyOnly: Bool = false

    public init(source: CGImage, config: Config = .default, canvasWidth: Int = 1250, canvasHeight: Int = 600) {
        self.source = source
        self.config = config
        self.canvasWidth = max(canvasWidth, 1)
        self.canvasHeight = max(canvasHeight, 1)
        self.scene = Scene(crop: VRect(x: 0, y: 0, width: source.width, height: source.height), shapes: [], factor: 1.0)
        self.currentImage = source
        self.currentSurface = PixelSurface(image: source)
        self.tool = .select
        self.color = .red
        self.thickness = 3
        self.status = hint()
        self.layout()
    }

    // MARK: Coordinate & Scale Math

    public func fitScale() -> Double {
        ViewportMath.fitWithin(
            imageW: currentImage.width,
            imageH: currentImage.height,
            limitW: canvasWidth,
            limitH: canvasHeight
        )
    }

    public func viewScale() -> Double {
        scene.factor * scale
    }

    public func layout() {
        let fit = fitScale()
        let maxZ = max(1.0, EditorConstants.maxDisplayScale / max(fit, 0.0001))
        zoom = min(max(zoom, 1.0), maxZ)
        scale = fit * zoom

        let viewW = max(Int((Double(currentImage.width) * scale).rounded()), 1)
        let viewH = max(Int((Double(currentImage.height) * scale).rounded()), 1)
        panX = ViewportMath.clampPan(pan: panX, viewSide: viewW, canvasSide: canvasWidth)
        panY = ViewportMath.clampPan(pan: panY, viewSide: viewH, canvasSide: canvasHeight)

        let vx = (canvasWidth - viewW) / 2 + panX
        let vy = EditorConstants.toolbarHeight + (canvasHeight - viewH) / 2 + panY
        view = VRect(x: vx, y: vy, width: viewW, height: viewH)
        invalidateCanvas()
    }

    public func invalidateCanvas() {
        canvasReady = false
        backgroundReady = false
        pickerDirtyOnly = false
    }

    public func invalidateToolbar() {
        backgroundReady = false
        pickerDirtyOnly = false
    }

    public func toClient(_ captureRect: VRect) -> VRect {
        let margin = scene.margin
        let vs = viewScale()
        let x = view.x + Int((Double(captureRect.x - scene.crop.x + margin) * vs).rounded())
        let y = view.y + Int((Double(captureRect.y - scene.crop.y + margin) * vs).rounded())
        let w = Int((Double(captureRect.width) * vs).rounded())
        let h = Int((Double(captureRect.height) * vs).rounded())
        return VRect(x: x, y: y, width: w, height: h)
    }

    public func toClientPoint(_ capturePoint: VPoint) -> VPoint {
        let margin = scene.margin
        let vs = viewScale()
        let x = view.x + Int((Double(capturePoint.x - scene.crop.x + margin) * vs).rounded())
        let y = view.y + Int((Double(capturePoint.y - scene.crop.y + margin) * vs).rounded())
        return VPoint(x: x, y: y)
    }

    public func toSourcePoint(_ clientPoint: VPoint) -> VPoint {
        let margin = scene.margin
        let vs = max(viewScale(), 0.0001)
        let x = scene.crop.x + Int((Double(clientPoint.x - view.x) / vs).rounded(.down)) - margin
        let y = scene.crop.y + Int((Double(clientPoint.y - view.y) / vs).rounded(.down)) - margin
        return VPoint(x: x, y: y)
    }

    public func toSourceRect(_ clientRect: VRect) -> VRect {
        let p1 = toSourcePoint(VPoint(clientRect.x, clientRect.y))
        let p2 = toSourcePoint(VPoint(clientRect.right, clientRect.bottom))
        return VRect.from(p1: p1, p2: p2)
    }

    public func toImagePoint(_ clientPoint: VPoint) -> VPoint {
        let s = max(scale, 0.0001)
        let x = Int((Double(clientPoint.x - view.x) / s).rounded(.down))
        let y = Int((Double(clientPoint.y - view.y) / s).rounded(.down))
        return VPoint(x: x, y: y)
    }

    public func toSourceDelta(_ dx: Int, _ dy: Int) -> (Int, Int) {
        let vs = max(viewScale(), 0.0001)
        return (Int((Double(dx) / vs).rounded()), Int((Double(dy) / vs).rounded()))
    }

    // MARK: Status, Options & Popover Visibility

    public func hint() -> String {
        "\(tool.label) (\(config.keyName(for: tool)))"
    }

    public func toolbarMessage() -> String {
        if !hoverMuted, let act = hoveredAction {
            let key = (act == .copy) ? config.copy.displayString : config.save.displayString
            return "\(act.label)  (\(key))"
        }
        if let t = hoveredTool {
            return "\(t.label)  (\(config.keyName(for: t)))"
        }
        if hoveredSnap {
            return config.snapEdges ? "Alinhar às bordas: ligado" : "Alinhar às bordas: desligado"
        }
        return status
    }

    public var hasValidSelection: Bool {
        selected >= 0 && selected < scene.shapes.count
    }

    public var selectedShape: Shape? {
        hasValidSelection ? scene.shapes[selected] : nil
    }

    public var hasOptions: Bool {
        if typing { return true }
        if hasValidSelection { return true }
        return tool.isDrawingTool
    }

    public var showsOptionsPanel: Bool {
        if dragging { return false }
        if popover == .resize || popover == .zoom { return false }
        return hasOptions
    }

    public var optionsTool: Tool {
        if typing { return .text }
        if let s = selectedShape { return s.tool }
        return tool
    }

    public var currentColor: VColor {
        if typing { return color }
        if let s = selectedShape { return s.color }
        return color
    }

    public var currentThickness: Int {
        if typing { return thickness }
        if let s = selectedShape { return s.thickness }
        return thickness
    }

    public var currentStyle: Style {
        if typing { return style }
        if let s = selectedShape { return s.style }
        return style
    }

    public func settlePalette() {
        if !showsOptionsPanel || !optionsTool.hasSwatch {
            paletteOpen = false
        }
    }

    public func isCovered(_ p: VPoint) -> Bool {
        if showsOptionsPanel && EditorLayout.optionsRect(for: optionsTool, canvasWidth: canvasWidth).contains(p) {
            return true
        }
        if paletteOpen && EditorLayout.paletteRect(for: optionsTool, canvasWidth: canvasWidth).contains(p) {
            return true
        }
        if popover == .resize && EditorLayout.resizePanelRect(canvasWidth: canvasWidth).contains(p) {
            return true
        }
        if popover == .zoom && EditorLayout.zoomPanelRect(canvasWidth: canvasWidth).contains(p) {
            return true
        }
        return false
    }

    public func showsImage(at p: VPoint) -> Bool {
        guard p.y >= EditorConstants.toolbarHeight else { return false }
        guard view.contains(p) else { return false }
        if isCovered(p) { return false }
        if popover == .rulerHelp && EditorLayout.rulerHelpRect(canvasWidth: canvasWidth).contains(p) {
            return false
        }
        return true
    }

    // MARK: History & Scene Rendering

    public func record() {
        discardedFuture = future
        past.append(scene)
        future.removeAll()
    }

    public func recordBefore(_ snapshot: Scene) {
        discardedFuture = future
        past.append(snapshot)
        future.removeAll()
    }

    @discardableResult
    public func apply(skipIndex: Int = -1) -> Bool {
        guard let rendered = Renderer.renderScene(source: source, scene: scene, skipIndex: skipIndex) else {
            return false
        }
        currentImage = rendered
        currentSurface = PixelSurface(image: rendered)
        discardedFuture = nil
        layout()
        return true
    }

    public func rollback() {
        if let prev = past.popLast() {
            scene = prev
        }
        if let savedFuture = discardedFuture {
            future = savedFuture
            discardedFuture = nil
        }
        _ = apply()
    }

    public func undo() -> Bool {
        if typing { finishText() }
        guard let prev = past.popLast() else {
            status = "Não há nada para desfazer"
            invalidateToolbar()
            return false
        }
        let backup = scene
        future.append(scene)
        scene = prev
        selected = -1
        settlePalette()
        if !apply() {
            scene = backup
            _ = future.popLast()
            past.append(prev)
            status = "Falha ao desfazer"
            invalidateToolbar()
            return false
        }
        status = "Desfeito"
        invalidateToolbar()
        return true
    }

    public func redo() -> Bool {
        if typing { finishText() }
        guard let next = future.popLast() else {
            status = "Não há nada para refazer"
            invalidateToolbar()
            return false
        }
        let backup = scene
        past.append(scene)
        scene = next
        selected = -1
        settlePalette()
        if !apply() {
            scene = backup
            _ = past.popLast()
            future.append(next)
            status = "Falha ao refazer"
            invalidateToolbar()
            return false
        }
        status = "Refeito"
        invalidateToolbar()
        return true
    }

    // MARK: Window Resize

    public func resizeCanvas(width: Int, height: Int) {
        let newH = height - EditorConstants.toolbarHeight
        guard width > 0, newH > 0 else { return }
        if width == canvasWidth && newH == canvasHeight { return }
        endActiveGesture()
        let oldScale = scale
        let oldZoom = zoom
        canvasWidth = width
        canvasHeight = newH
        zoomAnchor = nil
        zoom = ViewportMath.zoomAfterResize(zoom: oldZoom, oldScale: oldScale, newFitScale: fitScale())
        layout()
    }

    public func endActiveGesture() {
        if grabbing {
            if let orig = grabbed {
                scene.shapes.insert(orig, at: min(grabIndex, scene.shapes.count))
                grabbed = nil
                grab = .none
                grabLens = false
                activeGuides = []
                _ = apply()
            }
        }
        dragging = false
        sliding = false
        panning = false
        strokeTrail = []
    }

    public var grabbing: Bool { grab != .none && grabbed != nil }

    // MARK: Tool Switching & Backdrop

    public func chooseTool(_ next: Tool) {
        if typing { finishText() }
        let prev = tool
        if !Tool.sameFamily(prev, next) {
            color = next.defaultColor
            thickness = next.defaultThickness
        }
        if prev == .text && next != .text {
            style.filled = false
        } else if next == .text {
            style.filled = true
        }
        if prev == .magnifier && next != .magnifier {
            style.rounded = false
        } else if next == .magnifier {
            style.rounded = true
        }

        tool = next
        selected = -1
        probe = .none
        probeShape = nil
        paletteOpen = false
        popover = (next == .ruler) ? .rulerHelp : .none
        status = hint()

        if next == .backdrop {
            useBackdrop()
        } else {
            invalidateToolbar()
        }
    }

    public func useBackdrop() {
        if let idx = scene.backdropIndex {
            selected = idx
            status = "Moldura selecionada"
            invalidateToolbar()
            return
        }
        record()
        let b = Shape(
            tool: .backdrop,
            area: VRect(),
            color: .backdropDefault,
            thickness: Tool.backdrop.defaultThickness,
            style: Style(rounded: true, shadow: true)
        )
        scene.shapes.append(b)
        selected = scene.shapes.count - 1
        if !apply() {
            rollback()
            status = "Falha ao aplicar moldura"
        } else {
            status = "Moldura adicionada"
        }
        invalidateToolbar()
    }

    public func toggleSnapEdges() {
        config.snapEdges.toggle()
        status = config.snapEdges ? "Alinhar às bordas: ligado" : "Alinhar às bordas: desligado"
        invalidateToolbar()
    }

    // MARK: Options Mutations (Color, Thickness, Style)

    private func setsDefault(for target: Shape) -> Bool {
        target.tool != .backdrop && Tool.sameFamily(target.tool, tool)
    }

    public func setColor(_ newColor: VColor) {
        paletteOpen = false
        if typing {
            if color == newColor { return }
            color = newColor
            status = "Cor alterada"
            invalidateToolbar()
            return
        }
        if hasValidSelection {
            var shape = scene.shapes[selected]
            if shape.color == newColor { return }
            record()
            shape.color = newColor
            scene.shapes[selected] = shape
            if setsDefault(for: shape) { color = newColor }
            if !apply() { rollback(); return }
            status = "Cor alterada"
            invalidateToolbar()
            return
        }
        color = newColor
        status = "Cor alterada"
        invalidateToolbar()
    }

    public func setThickness(_ raw: Int, singleUndoGroup: Bool = false, wheelLabel: String? = nil) {
        let newT = min(max(raw, EditorConstants.minThickness), EditorConstants.maxThickness)
        if typing {
            if thickness == newT { return }
            thickness = newT
            typedArea = Renderer.textFit(area: typedArea, text: typed + "|", thickness: newT)
            status = wheelLabel ?? "Espessura: \(newT)"
            invalidateToolbar()
            return
        }
        if hasValidSelection && !dragging {
            var shape = scene.shapes[selected]
            if shape.thickness == newT { return }
            let before = scene
            shape.thickness = newT
            if shape.tool == .text {
                shape.area = Renderer.textFit(area: shape.area, text: shape.text, thickness: newT)
            } else if shape.tool == .counter, let center = shape.points.first {
                shape.area = SelectionMath.counterBox(center: center, thickness: newT)
            }
            if !singleUndoGroup || !slideRecorded {
                recordBefore(before)
                if singleUndoGroup { slideRecorded = true }
            }
            scene.shapes[selected] = shape
            if setsDefault(for: shape) { thickness = newT }
            if !apply() { rollback(); return }
            status = wheelLabel ?? "Espessura: \(newT)"
            invalidateToolbar()
            return
        }
        if thickness == newT { return }
        thickness = newT
        status = wheelLabel ?? "Espessura: \(newT)"
        invalidateToolbar()
    }

    public func chooseStyle(slot: Int) {
        guard slot >= 0 && slot < StyleCatalog.buttons.count else { return }
        let def = StyleCatalog.buttons[slot]
        if typing {
            let next = style.applying(def.value, fields: def.writes)
            if next == style { return }
            style = next
            status = def.name
            invalidateToolbar()
            return
        }
        if hasValidSelection {
            var shape = scene.shapes[selected]
            let next = shape.style.applying(def.value, fields: def.writes)
            if next == shape.style { return }
            record()
            shape.style = next
            scene.shapes[selected] = shape
            if shape.tool == tool && tool != .backdrop {
                style = style.applying(def.value, fields: def.writes)
            }
            if !apply() { rollback(); return }
            status = def.name
            invalidateToolbar()
            return
        }
        style = style.applying(def.value, fields: def.writes)
        status = def.name
        invalidateToolbar()
    }

    // MARK: Resize Factor

    public func chooseResize(index: Int) {
        guard index >= 0 && index < EditorConstants.resizeFactors.count else { return }
        let factor = EditorConstants.resizeFactors[index]
        let label = EditorConstants.resizeLabels[index]
        if abs(scene.factor - factor) < 0.0001 {
            status = "A imagem já está em \(label)"
            popover = .none
            invalidateToolbar()
            return
        }
        if typing { finishText() }
        record()
        scene.factor = factor
        popover = .none
        if !apply() {
            rollback()
            status = "Falha ao redimensionar para \(label)"
            invalidateToolbar()
            return
        }
        status = "Imagem em \(label): \(currentImage.width)x\(currentImage.height)px"
        invalidateToolbar()
    }

    // MARK: Zoom & Pan

    public func zoomAt(anchor: VPoint, factor: Double) {
        let fit = fitScale()
        let oldScale = scale
        let targetScale = min(max(oldScale * factor, fit), EditorConstants.maxDisplayScale)
        let newZoom = targetScale / max(fit, 0.0001)
        if abs(newZoom - zoom) < 0.0001 { return }

        if zoomAnchor != anchor {
            zoomAnchor = anchor
            zoomFocusX = Double(anchor.x - view.x) / max(oldScale, 0.0001)
            zoomFocusY = Double(anchor.y - view.y) / max(oldScale, 0.0001)
        }

        zoom = newZoom
        let newScale = fit * zoom
        let viewW = max(Int((Double(currentImage.width) * newScale).rounded()), 1)
        let viewH = max(Int((Double(currentImage.height) * newScale).rounded()), 1)
        let baseX = (canvasWidth - viewW) / 2
        let baseY = EditorConstants.toolbarHeight + (canvasHeight - viewH) / 2
        let desiredViewX = Int((Double(anchor.x) - zoomFocusX * newScale).rounded())
        let desiredViewY = Int((Double(anchor.y) - zoomFocusY * newScale).rounded())
        panX = desiredViewX - baseX
        panY = desiredViewY - baseY
        layout()
        status = "Zoom \(Int((scale * 100.0).rounded()))%"
        invalidateToolbar()
    }

    public func zoomBy(steps: Int) {
        let center = VPoint(canvasWidth / 2, EditorConstants.toolbarHeight + canvasHeight / 2)
        let factor = pow(EditorConstants.zoomStep, Double(steps))
        zoomAt(anchor: center, factor: factor)
    }

    public func zoomFit() {
        zoom = 1.0
        panX = 0
        panY = 0
        zoomAnchor = nil
        layout()
        status = "Zoom \(Int((scale * 100.0).rounded()))%: a imagem inteira"
        invalidateToolbar()
    }

    public func zoomActual() {
        let fit = fitScale()
        zoom = max(1.0, 1.0 / max(fit, 0.0001))
        zoomAnchor = nil
        layout()
        status = "Zoom \(Int((scale * 100.0).rounded()))%"
        invalidateToolbar()
    }

    public func zoomSelection() {
        guard let shape = selectedShape else {
            status = "Escolha uma marcação para aproximar dela"
            invalidateToolbar()
            return
        }
        if shape.tool == .backdrop {
            zoomFit()
            return
        }
        let fit = fitScale()
        let area = shape.area
        let imgW = max(Double(area.width) * scene.factor, 1.0)
        let imgH = max(Double(area.height) * scene.factor, 1.0)
        let targetW = Double(canvasWidth) * EditorConstants.focusFill
        let targetH = Double(canvasHeight) * EditorConstants.focusFill
        let desiredScale = min(max(min(targetW / imgW, targetH / imgH), fit), EditorConstants.maxDisplayScale)
        zoom = desiredScale / max(fit, 0.0001)
        zoomAnchor = nil

        let newScale = fit * zoom
        let viewW = max(Int((Double(currentImage.width) * newScale).rounded()), 1)
        let viewH = max(Int((Double(currentImage.height) * newScale).rounded()), 1)
        let margin = scene.margin
        let shapeMidImgX = (Double(area.midX - scene.crop.x + margin) * scene.factor) * newScale
        let shapeMidImgY = (Double(area.midY - scene.crop.y + margin) * scene.factor) * newScale
        let baseX = (canvasWidth - viewW) / 2
        let baseY = EditorConstants.toolbarHeight + (canvasHeight - viewH) / 2
        panX = (canvasWidth / 2) - baseX - Int(shapeMidImgX.rounded())
        panY = (EditorConstants.toolbarHeight + canvasHeight / 2) - baseY - Int(shapeMidImgY.rounded())
        layout()
        status = "Zoom \(Int((scale * 100.0).rounded()))%"
        invalidateToolbar()
    }

    // MARK: Shape Hit Testing & Selection

    public func clientStrokePoints(of shape: Shape) -> [VPoint] {
        guard shape.tool.isStrokeTool else { return [] }
        return shape.points.map { toClientPoint($0) }
    }

    public func grabAt(_ p: VPoint) -> SelectionMath.HitPart {
        guard let shape = selectedShape else { return SelectionMath.HitPart(.none) }
        let cArea = toClient(shape.area)
        let cLens = (shape.tool == .magnifier) ? toClient(shape.lensRect) : nil
        return SelectionMath.partAt(
            p,
            shape: shape,
            clientArea: cArea,
            clientLens: cLens,
            clientStroke: clientStrokePoints(of: shape),
            viewScale: viewScale()
        )
    }

    public func shapeAt(_ p: VPoint) -> Int {
        for idx in stride(from: scene.shapes.count - 1, through: 0, by: -1) {
            let s = scene.shapes[idx]
            let cArea = toClient(s.area)
            let cLens = (s.tool == .magnifier) ? toClient(s.lensRect) : nil
            if SelectionMath.hitsBody(p, shape: s, clientArea: cArea, clientLens: cLens, clientStroke: clientStrokePoints(of: s)) {
                return idx
            }
        }
        return -1
    }

    public func cursorAt(_ p: VPoint) -> EditorCursor {
        if panning { return .closedHand }
        if p.y < EditorConstants.toolbarHeight || isCovered(p) {
            return .arrow
        }
        let part = grabAt(p)
        if part.grab != .none {
            return EditorCursor.forGrab(part.grab)
        }
        if tool == .select {
            if shapeAt(p) >= 0 || !view.contains(p) {
                return .arrow
            }
            return .crosshair
        }
        if tool == .text && view.contains(p) {
            return .iBeam
        }
        return .crosshair
    }

    // MARK: Eyedropper Sampling & Copy

    @discardableResult
    public func sampleCursor(_ p: VPoint) -> Bool {
        lastCursor = p
        guard showsImage(at: p), let surface = currentSurface else { return false }
        let ip = toImagePoint(p)
        guard let c = surface.pixel(at: ip.x, ip.y) else { return false }
        if c != sampled {
            sampled = c
            return true
        }
        return false
    }

    public func copySampledColor(darkest: Bool) -> String? {
        var c = sampled
        if showsImage(at: lastCursor), let surface = currentSurface {
            let ip = toImagePoint(lastCursor)
            if darkest {
                let reach = max(Int(Double(EditorConstants.pickerReach) / max(scale, 0.0001)), 1)
                if let d = surface.darkestPixel(around: ip.x, ip.y, reach: reach) {
                    c = d
                    sampled = d
                }
            } else if let px = surface.pixel(at: ip.x, ip.y) {
                c = px
                sampled = px
            }
        }
        let formatted = ColorPicker.format(c, index: colorFormat)
        status = "Copiado \(formatted)"
        invalidateToolbar()
        return formatted
    }

    // MARK: Live Text Input

    public func startText(clientArea: VRect) {
        let srcArea = toSourceRect(clientArea)
        let h = Int(Renderer.textHeight(thickness: CGFloat(thickness)))
        let isClick = (srcArea.width < h)
        let width = isClick
            ? min(h * EditorConstants.textMinColumns, scene.crop.width)
            : min(max(srcArea.width, 1), scene.crop.width)
        let maxX = max(scene.crop.x, scene.crop.right - width)
        let x = min(max(srcArea.x, scene.crop.x), maxX)
        let initialBox = Renderer.textFit(area: VRect(x: x, y: srcArea.y, width: width, height: h), text: "|", thickness: thickness)
        let y: Int
        if isClick {
            let maxY = max(scene.crop.y, scene.crop.bottom - initialBox.height)
            y = min(max(srcArea.y - initialBox.height / 2, scene.crop.y), maxY)
        } else {
            let maxY = max(scene.crop.y, scene.crop.bottom - initialBox.height)
            y = min(max(srcArea.y, scene.crop.y), maxY)
        }

        typing = true
        typed = ""
        typedAt = -1
        typedArea = VRect(x: x, y: y, width: width, height: initialBox.height)
        beforeRewrite = nil
        rewriteFuture = nil
        selected = -1
        status = "Digite o texto · Enter quebra linha · Cmd+Enter confirma · Esc cancela"
        invalidateToolbar()
    }

    public func editText(at index: Int) {
        guard index >= 0 && index < scene.shapes.count else { return }
        let shape = scene.shapes[index]
        guard shape.tool == .text else { return }

        beforeRewrite = (color, thickness, style)
        rewriteFuture = future
        record()
        scene.shapes.remove(at: index)
        _ = apply()

        color = shape.color
        thickness = shape.thickness
        style = shape.style
        typing = true
        typed = shape.text
        typedAt = index
        typedArea = Renderer.textFit(area: shape.area, text: typed + "|", thickness: thickness)
        selected = -1
        status = "Editando texto · Cmd+Enter confirma · Esc cancela"
        invalidateToolbar()
    }

    public func insertTypedString(_ text: String) {
        guard typing else { return }
        var changed = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v == 0x08 {
                if !typed.isEmpty { typed.removeLast(); changed = true }
            } else if v == 0x0D || v == 0x0A {
                typed.append("\n")
                changed = true
            } else if v < 0x20 || v == 0x7F {
                continue
            } else {
                typed.unicodeScalars.append(scalar)
                changed = true
            }
        }
        if changed {
            typedArea = Renderer.textFit(area: typedArea, text: typed + "|", thickness: thickness)
        }
    }

    public func backspaceTyped() {
        guard typing, !typed.isEmpty else { return }
        typed.removeLast()
        typedArea = Renderer.textFit(area: typedArea, text: typed + "|", thickness: thickness)
    }

    public func finishText() {
        guard typing else { return }
        typing = false
        var trimmed = typed
        while let last = trimmed.last, last == " " || last == "\t" || last == "\n" {
            trimmed.removeLast()
        }

        let insertAt = typedAt
        let savedDefaults = beforeRewrite
        beforeRewrite = nil
        rewriteFuture = nil
        typedAt = -1
        typed = ""

        if trimmed.isEmpty {
            if let def = savedDefaults {
                color = def.color; thickness = def.thickness; style = def.style
            }
            if insertAt >= 0 {
                // Re-edit erased all text -> keep deletion already recorded
                selected = -1
                status = "Texto apagado"
                _ = apply()
            } else {
                status = hint()
            }
            invalidateToolbar()
            return
        }

        let finalBox = Renderer.textFit(area: typedArea, text: trimmed, thickness: thickness)
        let shape = Shape(
            tool: .text,
            area: finalBox,
            color: color,
            thickness: thickness,
            style: style,
            text: trimmed
        )

        if insertAt >= 0 {
            let idx = min(insertAt, scene.shapes.count)
            scene.shapes.insert(shape, at: idx)
            selected = idx
            if let def = savedDefaults {
                color = def.color; thickness = def.thickness; style = def.style
            }
        } else {
            record()
            scene.shapes.append(shape)
            selected = scene.shapes.count - 1
        }
        if !apply() {
            rollback()
            status = "Falha ao adicionar texto"
        } else {
            status = "Texto desenhado"
        }
        invalidateToolbar()
    }

    public func cancelText() {
        guard typing else { return }
        typing = false
        typed = ""
        let wasRewrite = typedAt >= 0
        typedAt = -1
        if let def = beforeRewrite {
            color = def.color; thickness = def.thickness; style = def.style
            beforeRewrite = nil
        }
        if wasRewrite {
            if let prev = past.popLast() {
                scene = prev
            }
            if let savedFuture = rewriteFuture {
                future = savedFuture
                rewriteFuture = nil
            }
            _ = apply()
        }
        status = hint()
        invalidateToolbar()
    }

    // MARK: Ruler Keyboard Probe

    public func startProbe(_ newProbe: Probe) {
        guard tool == .ruler, !typing, !dragging, !grabbing else { return }
        if popover == .rulerHelp { popover = .none }
        probe = newProbe
        updateProbe(at: lastCursor)
    }

    public func updateProbe(at clientPoint: VPoint) {
        guard probe != .none, showsImage(at: clientPoint), let surface = currentSurface else {
            probeShape = nil
            return
        }
        let imgPt = toImagePoint(clientPoint)
        guard let imgRun = RulerMath.measureRun(in: surface, at: imgPt.x, imgPt.y, probe: probe) else {
            probeShape = nil
            return
        }
        let margin = scene.margin
        let f = max(scene.factor, 0.0001)
        let sx = scene.crop.x + Int((Double(imgRun.x) / f).rounded()) - margin
        let sy = scene.crop.y + Int((Double(imgRun.y) / f).rounded()) - margin
        let sw = Int((Double(imgRun.width) / f).rounded())
        let sh = Int((Double(imgRun.height) / f).rounded())
        let rawSrc = VRect(x: sx, y: sy, width: sw, height: sh)
        // Intersect with crop while allowing 0-width or 0-height ruler lines
        let nx0 = min(max(rawSrc.x, scene.crop.x), scene.crop.right)
        let ny0 = min(max(rawSrc.y, scene.crop.y), scene.crop.bottom)
        let nx1 = min(max(rawSrc.right, scene.crop.x), scene.crop.right)
        let ny1 = min(max(rawSrc.bottom, scene.crop.y), scene.crop.bottom)
        let clipped = VRect(x: nx0, y: ny0, width: max(0, nx1 - nx0), height: max(0, ny1 - ny0))
        if clipped.width == 0 && clipped.height == 0 {
            probeShape = nil
            return
        }
        probeShape = Shape(
            tool: .ruler,
            area: clipped,
            color: color,
            thickness: thickness,
            style: style,
            origin: .topLeft
        )
    }

    public func finishProbe() {
        guard probe != .none else { return }
        defer {
            probe = .none
            probeShape = nil
        }
        guard let s = probeShape, RulerMath.length(of: s.area) > 0 else { return }
        record()
        scene.shapes.append(s)
        selected = scene.shapes.count - 1
        if !apply() {
            rollback()
            return
        }
        status = "Régua desenhada (\(RulerMath.length(of: s.area))px)"
        invalidateToolbar()
    }

    public func cancelProbe() {
        guard probe != .none else { return }
        probe = .none
        probeShape = nil
    }

    // MARK: Mouse Events

    public func mouseDown(at p: VPoint, shift: Bool = false) -> EditorOutcome {
        if panning { return .none }
        lastCursor = p
        shiftHeld = shift

        // 1. Toolbar clicks
        if p.y < EditorConstants.toolbarHeight {
            return handleToolbarClick(at: p)
        }

        // 2. Popovers (resize, zoom)
        if popover == .resize {
            let panel = EditorLayout.resizePanelRect(canvasWidth: canvasWidth)
            if panel.contains(p) {
                for i in 0..<EditorConstants.resizeFactors.count {
                    if EditorLayout.resizeButtonRect(index: i, panel: panel).contains(p) {
                        chooseResize(index: i)
                        return .none
                    }
                }
                return .none
            }
            popover = .none
            return .none
        }

        if popover == .zoom {
            let panel = EditorLayout.zoomPanelRect(canvasWidth: canvasWidth)
            if panel.contains(p) {
                if EditorLayout.zoomMinusRect(panel: panel).contains(p) {
                    zoomBy(steps: -1)
                } else if EditorLayout.zoomPlusRect(panel: panel).contains(p) {
                    zoomBy(steps: 1)
                }
                return .none
            }
            popover = .none
            return .none
        }

        // 3. Color palette popover
        if paletteOpen {
            let pal = EditorLayout.paletteRect(for: optionsTool, canvasWidth: canvasWidth)
            if pal.contains(p) {
                for i in 0..<ColorPicker.quickColors.count {
                    if EditorLayout.paletteCellRect(index: i, palette: pal).contains(p) {
                        setColor(ColorPicker.quickColors[i])
                        return .none
                    }
                }
                if EditorLayout.paletteCustomButtonRect(palette: pal).contains(p) {
                    paletteOpen = false
                    return .requestColorPanel
                }
                return .none
            }
            paletteOpen = false
            return .none
        }

        // 4. Options panel
        if showsOptionsPanel {
            let oTool = optionsTool
            let panel = EditorLayout.optionsRect(for: oTool, canvasWidth: canvasWidth)
            if panel.contains(p) {
                if let sw = EditorLayout.swatchRect(for: oTool, canvasWidth: canvasWidth), sw.contains(p) {
                    paletteOpen.toggle()
                    return .none
                }
                let track = EditorLayout.sliderTrackRect(for: oTool, canvasWidth: canvasWidth)
                if track.contains(p) {
                    sliding = true
                    slideRecorded = false
                    setThickness(EditorLayout.thicknessAt(x: p.x, track: track), singleUndoGroup: true)
                    return .none
                }
                for (slot, rect) in EditorLayout.styleButtonRects(for: oTool, canvasWidth: canvasWidth) {
                    if rect.contains(p) {
                        chooseStyle(slot: slot)
                        return .none
                    }
                }
                return .none
            }
        }

        // Dismiss ruler help box on first click on canvas
        if popover == .rulerHelp {
            popover = .none
        }

        // 5. Active typing: clicking outside commits, inside stays typing
        if typing {
            let box = toClient(typedArea)
            if !box.contains(p) {
                finishText()
            }
            return .none
        }

        // 6. Active ruler probe: left click commits measured ruler
        if probe != .none {
            finishProbe()
            return .none
        }

        // 7. Grab handles or body of currently selected shape (takes priority over any tool!)
        let part = grabAt(p)
        if part.grab != .none && hasValidSelection {
            startGrab(part: part, at: p)
            return .none
        }

        // 8. Select tool
        if tool == .select {
            let hit = shapeAt(p)
            if hit >= 0 {
                selected = hit
                status = "Marcação selecionada"
                invalidateToolbar()
                let newPart = grabAt(p)
                if newPart.grab != .none {
                    startGrab(part: newPart, at: p)
                }
                return .none
            }
            if selected >= 0 {
                selected = -1
                settlePalette()
                status = hint()
                invalidateToolbar()
            }
            guard view.contains(p) else { return .none }
            dragging = true
            dragOrigin = p
            dragCursor = p
            return .none
        }

        // 9. Drawing tools
        if tool.isDrawingTool {
            guard view.contains(p) else { return .none }
            dragging = true
            dragOrigin = p
            dragCursor = p
            if tool.isStrokeTool {
                strokeTrail = [p]
            }
        }

        return .none
    }

    private func handleToolbarClick(at p: VPoint) -> EditorOutcome {
        if let action = EditorLayout.actionAt(p) {
            hoverMuted = true
            if typing { finishText() }
            return action == .copy ? .requestCopy : .requestSave
        }
        if let t = EditorLayout.toolAt(p) {
            hoverMuted = true
            chooseTool(t)
            return .none
        }
        if EditorLayout.snapButtonRect.contains(p) {
            hoverMuted = true
            toggleSnapEdges()
            return .none
        }
        if EditorLayout.hasRightBlocks(width: canvasWidth) {
            if EditorLayout.pickerBlockRect(width: canvasWidth).contains(p) {
                colorFormat = (colorFormat + 1) % ColorPicker.formatNames.count
                let name = ColorPicker.formatNames[colorFormat]
                let formatted = ColorPicker.format(sampled, index: colorFormat)
                status = "Tab copia em \(name): \(formatted)"
                invalidateToolbar()
                return .none
            }
            if EditorLayout.sizeBlockRect(width: canvasWidth).contains(p) {
                paletteOpen = false
                popover = (popover == .resize) ? .none : .resize
                return .none
            }
            if EditorLayout.zoomBlockRect(width: canvasWidth).contains(p) {
                paletteOpen = false
                popover = (popover == .zoom) ? .none : .zoom
                return .none
            }
        }
        return .none
    }

    private func startGrab(part: SelectionMath.HitPart, at p: VPoint) {
        guard hasValidSelection else { return }
        grabIndex = selected
        grabbed = scene.shapes.remove(at: selected)
        grab = part.grab
        grabLens = part.isLens
        grabStart = p
        dragOrigin = p
        dragCursor = p
        activeGuides = []
        _ = apply(skipIndex: -1)
    }

    public func mouseMove(at p: VPoint, shift: Bool = false) {
        lastCursor = p
        shiftHeld = shift

        if panning {
            panX = panOriginX + (p.x - panStart.x)
            panY = panOriginY + (p.y - panStart.y)
            zoomAnchor = nil
            layout()
            return
        }

        if sliding {
            let track = EditorLayout.sliderTrackRect(for: optionsTool, canvasWidth: canvasWidth)
            setThickness(EditorLayout.thicknessAt(x: p.x, track: track), singleUndoGroup: true)
            return
        }

        if grabbing {
            dragCursor = p
            updateGrabGuides()
            return
        }

        if dragging {
            dragCursor = clampedToView(p)
            if tool.isStrokeTool {
                if let last = strokeTrail.last {
                    if abs(dragCursor.x - last.x) + abs(dragCursor.y - last.y) >= EditorConstants.strokeStep {
                        strokeTrail.append(dragCursor)
                    }
                } else {
                    strokeTrail.append(dragCursor)
                }
            } else if tool.isSnapTool && !shift && !wasClick() {
                updateDragGuides()
            } else {
                activeGuides = []
            }
            return
        }

        if probe != .none {
            updateProbe(at: p)
            _ = sampleCursor(p)
            return
        }

        // Hover tracking on toolbar
        let oldHoverA = hoveredAction
        let oldHoverT = hoveredTool
        let oldHoverS = hoveredSnap
        if p.y < EditorConstants.toolbarHeight {
            hoveredAction = EditorLayout.actionAt(p)
            hoveredTool = EditorLayout.toolAt(p)
            hoveredSnap = EditorLayout.snapButtonRect.contains(p)
        } else {
            hoveredAction = nil
            hoveredTool = nil
            hoveredSnap = false
        }
        if hoveredAction != oldHoverA || hoveredTool != oldHoverT || hoveredSnap != oldHoverS {
            hoverMuted = false
            invalidateToolbar()
        } else {
            let colorChanged = sampleCursor(p)
            if colorChanged && backgroundReady {
                pickerDirtyOnly = true
            }
        }
    }

    public func mouseLeave() {
        if hoveredAction != nil || hoveredTool != nil || hoveredSnap {
            hoveredAction = nil
            hoveredTool = nil
            hoveredSnap = false
            hoverMuted = false
            invalidateToolbar()
        }
    }

    public func mouseUp(at p: VPoint, shift: Bool = false) {
        lastCursor = p
        shiftHeld = shift

        if sliding {
            sliding = false
            slideRecorded = false
            return
        }

        if grabbing {
            dragCursor = p
            finishGrab()
            return
        }

        if dragging {
            dragCursor = clampedToView(p)
            if tool.isStrokeTool {
                if let last = strokeTrail.last, last != dragCursor {
                    strokeTrail.append(dragCursor)
                }
            }
            finishDrag()
        }
    }

    public func doubleClick(at p: VPoint) -> EditorOutcome {
        if typing { return .none }
        if tool == .select && showsImage(at: p) {
            let hit = shapeAt(p)
            if hit >= 0 && scene.shapes[hit].tool == .text {
                editText(at: hit)
                return .none
            }
        }
        return mouseDown(at: p, shift: shiftHeld)
    }

    public func rightMouseDown(at p: VPoint) {
        guard p.y >= EditorConstants.toolbarHeight, !dragging, !sliding, !grabbing else { return }
        panning = true
        panStart = p
        panOriginX = panX
        panOriginY = panY
    }

    public func rightMouseUp() {
        panning = false
    }

    public func mouseWheel(deltaSteps: Int, ctrl: Bool, shift: Bool, at p: VPoint) {
        guard deltaSteps != 0 else { return }
        if grabbing { return }
        lastCursor = p

        let activeMod: WheelMode = ctrl ? .ctrl : (shift ? .shift : .plain)
        if activeMod != config.zoom && hasOptions {
            let label = ctrl ? "Ctrl + roda" : (shift ? "Shift + roda" : "Roda")
            setThickness(currentThickness + deltaSteps, singleUndoGroup: false, wheelLabel: "\(label): tamanho \(min(max(currentThickness + deltaSteps, 1), 12))")
            return
        }

        if dragging { return }
        let factor = pow(EditorConstants.zoomStep, Double(deltaSteps))
        zoomAt(anchor: p, factor: factor)
    }

    // MARK: Grab Preview & Commit

    private func snapReachCapture() -> Int {
        max(Int((Double(EditorConstants.guideReach) / max(viewScale(), 0.0001)).rounded()), 1)
    }

    public func currentGrabbedShape() -> Shape? {
        guard let orig = grabbed else { return nil }
        let (dx, dy) = toSourceDelta(dragCursor.x - grabStart.x, dragCursor.y - grabStart.y)
        let targets = Guides.targets(in: scene, enabled: config.snapEdges)
        let reach = snapReachCapture()

        if orig.tool.isDiagonalTool && (grab == .lineStart || grab == .lineEnd) {
            let (origFrom, origTo) = orig.lineEnds()
            let fixed = (grab == .lineStart) ? origTo : origFrom
            let rawMoved = (grab == .lineStart)
                ? VPoint(origFrom.x + dx, origFrom.y + dy)
                : VPoint(origTo.x + dx, origTo.y + dy)
            let snappedPt = Guides.snappedEndpoint(fixed: fixed, moved: rawMoved, others: targets, reach: reach)
            let newFrom = (grab == .lineStart) ? snappedPt : origFrom
            let newTo = (grab == .lineEnd) ? snappedPt : origTo
            var copy = orig
            copy.area = VRect.from(p1: newFrom, p2: newTo)
            copy.origin = Corner.from(origin: newFrom, cursor: newTo)
            return copy
        }

        if orig.tool == .counter && grab == .tip {
            var copy = orig
            let center = orig.points.first ?? orig.area.center
            let r = SelectionMath.counterRadius(thickness: Double(orig.thickness))
            let handleCapture = SelectionMath.tipHandlePoint(center: center, radius: r, angle: SelectionMath.tipAngle(of: orig))
            let newAim = VPoint(handleCapture.x + dx, handleCapture.y + dy)
            copy.points = [center, newAim]
            return copy
        }

        if orig.tool == .magnifier && grabLens {
            let origLens = orig.lensRect
            let res = SelectionMath.stretched(area: origLens, grab: grab, dx: dx, dy: dy)
            var copy = orig
            copy.setLensRect(res.rect)
            return copy
        }

        if grab == .body {
            let raw = orig.area.offset(dx: dx, dy: dy)
            let snapped = Guides.snapped(area: raw, others: targets, reach: reach)
            return orig.moved(dx: snapped.x - orig.area.x, dy: snapped.y - orig.area.y)
        }

        // Box handle stretch
        let res = Guides.snappedStretch(original: orig.area, grab: grab, dx: dx, dy: dy, others: targets, reach: reach)
        var copy = orig
        if res.crossedX || res.crossedY {
            copy = copy.flipped(across: res.crossedX, down: res.crossedY)
        }
        if orig.tool.isStrokeTool {
            copy.points = copy.points.map { SelectionMath.remap($0, from: orig.area, to: res.rect) }
        }
        copy.area = res.rect
        if orig.tool == .text {
            copy.area = Renderer.textFit(area: copy.area, text: copy.text, thickness: copy.thickness)
        }
        return copy
    }

    private func updateGrabGuides() {
        guard let orig = grabbed else { activeGuides = []; return }
        if grabLens || (orig.tool == .counter && grab == .tip) {
            activeGuides = []
            return
        }
        guard let preview = currentGrabbedShape() else { activeGuides = []; return }
        let targets = Guides.targets(in: scene, enabled: config.snapEdges)
        activeGuides = Guides.lines(for: preview.area, others: targets)
    }

    private func finishGrab() {
        guard let orig = grabbed else { return }
        let idx = min(grabIndex, scene.shapes.count)
        let movedShape = currentGrabbedShape() ?? orig
        let clicked = wasClick()

        grabbed = nil
        grab = .none
        grabLens = false
        activeGuides = []

        if clicked || movedShape == orig {
            scene.shapes.insert(orig, at: idx)
            selected = idx
            _ = apply()
            return
        }

        // Snapshot scene with original shape before recording
        var beforeScene = scene
        beforeScene.shapes.insert(orig, at: idx)
        recordBefore(beforeScene)

        scene.shapes.insert(movedShape, at: idx)
        selected = idx
        if !apply() {
            rollback()
            return
        }
        status = "Marcação ajustada"
        invalidateToolbar()
    }

    // MARK: Drag Creation Preview & Commit

    private func clampedToView(_ p: VPoint) -> VPoint {
        VPoint(
            x: min(max(p.x, view.x), view.right),
            y: min(max(p.y, view.y), view.bottom)
        )
    }

    public func wasClick() -> Bool {
        abs(dragCursor.x - dragOrigin.x) < EditorConstants.clickSlop &&
        abs(dragCursor.y - dragOrigin.y) < EditorConstants.clickSlop
    }

    public func effectiveDragPoints() -> (origin: VPoint, cursor: VPoint) {
        let end = shiftHeld ? SelectionMath.shiftSnap(tool: tool, origin: dragOrigin, cursor: dragCursor) : dragCursor
        return (dragOrigin, end)
    }

    public func currentDragCaptureArea() -> (area: VRect, origin: Corner) {
        let (cOrig, cEnd) = effectiveDragPoints()
        var sOrig = toSourcePoint(cOrig)
        var sEnd = toSourcePoint(cEnd)
        if tool.isSnapTool && !shiftHeld && !wasClick() {
            let targets = Guides.targets(in: scene, enabled: config.snapEdges)
            let snapped = Guides.snappedBox(origin: sOrig, cursor: sEnd, others: targets, reach: snapReachCapture())
            sOrig = snapped.0
            sEnd = snapped.1
        }
        return (VRect.from(p1: sOrig, p2: sEnd), Corner.from(origin: sOrig, cursor: sEnd))
    }

    private func updateDragGuides() {
        let (area, _) = currentDragCaptureArea()
        let targets = Guides.targets(in: scene, enabled: config.snapEdges)
        activeGuides = Guides.lines(for: area, others: targets)
    }

    private func finishDrag() {
        dragging = false
        activeGuides = []
        let clicked = wasClick()

        // 1. Crop with Select tool
        if tool == .select {
            let dragRect = VRect.from(p1: dragOrigin, p2: dragCursor)
            guard dragRect.width >= EditorConstants.cropMinDrag && dragRect.height >= EditorConstants.cropMinDrag else {
                return
            }
            let srcRect = toSourceRect(dragRect).overlap(scene.crop)
            guard srcRect.width >= 1 && srcRect.height >= 1 else { return }
            record()
            scene.crop = srcRect
            selected = -1
            settlePalette()
            if !apply() {
                rollback()
                return
            }
            status = "Recortado para \(srcRect.width)x\(srcRect.height)px"
            invalidateToolbar()
            return
        }

        // 2. Click-to-select with non-click drawing tools
        if clicked && !tool.isClickTool {
            let hit = shapeAt(dragOrigin)
            if hit >= 0 {
                selected = hit
                status = "Marcação selecionada"
                invalidateToolbar()
                strokeTrail = []
                return
            }
        }

        // 3. Text tool opens live editor
        if tool == .text {
            let box = VRect.from(p1: dragOrigin, p2: dragCursor)
            startText(clientArea: box)
            return
        }

        // 4. Counter tool
        if tool == .counter {
            let targets = Guides.targets(in: scene, enabled: config.snapEdges)
            let rawCenter = toSourcePoint(dragOrigin)
            let center = Guides.snappedCenter(center: rawCenter, thickness: thickness, others: targets, reach: snapReachCapture())
            let r = Int(SelectionMath.counterRadius(thickness: Double(thickness)))
            let aimRaw = toSourcePoint(dragCursor)
            let dx = aimRaw.x - center.x
            let dy = aimRaw.y - center.y
            let aim = (dx * dx + dy * dy > r * r) ? aimRaw : VPoint(center.x + r, center.y + r)
            let shape = Shape(
                tool: .counter,
                area: SelectionMath.counterBox(center: center, thickness: thickness),
                color: color,
                thickness: thickness,
                style: style,
                points: [center, aim]
            )
            addShape(shape)
            return
        }

        // 5. Freehand & Highlighter
        if tool.isStrokeTool {
            let pts = strokeTrail.map { toSourcePoint($0) }
            strokeTrail = []
            guard !pts.isEmpty else { return }
            let box = VRect.bounds(of: pts)
            let shape = Shape(
                tool: tool,
                area: box,
                color: color,
                thickness: thickness,
                style: style,
                points: pts
            )
            addShape(shape)
            return
        }

        // 6. Standard box / diagonal / blur / magnifier
        let (srcArea, corner) = currentDragCaptureArea()
        guard SelectionMath.isUsable(srcArea, tool: tool) else { return }

        var shape = Shape(
            tool: tool,
            area: srcArea,
            color: color,
            thickness: thickness,
            style: style,
            origin: corner
        )
        if tool == .magnifier {
            let lens = MagnifierMath.lensWithin(area: srcArea, origin: corner, crop: scene.crop)
            shape.setLensRect(lens)
        }
        addShape(shape)
    }

    private func addShape(_ shape: Shape) {
        record()
        scene.shapes.append(shape)
        selected = scene.shapes.count - 1
        if !apply() {
            rollback()
            status = "Falha ao desenhar \(shape.tool.label)"
            invalidateToolbar()
            return
        }
        status = "\(shape.tool.label) desenhado"
        invalidateToolbar()
    }

    // MARK: Keyboard Handling

    public func deleteSelected() {
        guard hasValidSelection else { return }
        record()
        scene.shapes.remove(at: selected)
        selected = -1
        settlePalette()
        if !apply() {
            rollback()
            return
        }
        status = "Marcação apagada"
        invalidateToolbar()
    }

    public func handleEscape() -> EditorOutcome {
        if typing {
            cancelText()
            return .none
        }
        if probe != .none {
            cancelProbe()
            return .none
        }
        if popover != .none {
            popover = .none
            return .none
        }
        if paletteOpen {
            paletteOpen = false
            return .none
        }
        if hasValidSelection {
            selected = -1
            settlePalette()
            status = hint()
            invalidateToolbar()
            return .none
        }
        return .requestClose
    }

    public func handleKeyDown(keyCode: UInt32, modifiers: KeyModifiers) -> EditorOutcome {
        if dragging || grabbing { return .none }

        // Escape always handled
        if keyCode == KeyCodeMap.keyEscape {
            return handleEscape()
        }

        // Typing mode intercepts keys
        if typing {
            if keyCode == KeyCodeMap.keyReturn && (modifiers.contains(.cmd) || modifiers.contains(.ctrl)) {
                finishText()
                return .none
            }
            if keyCode == KeyCodeMap.keyDelete {
                backspaceTyped()
                return .none
            }
            // Allow save/copy/undo/redo shortcuts even while typing
            let combo = KeyCombo(modifiers: modifiers, keyCode: keyCode)
            if combo == config.copy { finishText(); return .requestCopy }
            if combo == config.save { finishText(); return .requestSave }
            if combo == config.undo { _ = undo(); return .none }
            if combo == config.redo { _ = redo(); return .none }
            return .none
        }

        // Editor action shortcuts (from config)
        let combo = KeyCombo(modifiers: modifiers, keyCode: keyCode)
        if combo == config.copy { return .requestCopy }
        if combo == config.save { return .requestSave }
        if combo == config.undo { _ = undo(); return .none }
        if combo == config.redo { _ = redo(); return .none }

        // Also support Cmd+Y / Ctrl+Shift+Z as alternate redo convenience
        if (modifiers == [.cmd] || modifiers == [.ctrl]) && keyCode == KeyCodeMap.keyY {
            _ = redo()
            return .none
        }

        // Fixed zoom shortcuts: Cmd or Ctrl + (+, -, 0, 1, 2)
        if modifiers == [.cmd] || modifiers == [.ctrl] || modifiers == [.cmd, .shift] || modifiers == [.ctrl, .shift] {
            switch keyCode {
            case KeyCodeMap.keyEqual, KeyCodeMap.keyKeypadPlus:
                zoomBy(steps: 1); return .none
            case KeyCodeMap.keyMinus, KeyCodeMap.keyKeypadMinus:
                zoomBy(steps: -1); return .none
            case KeyCodeMap.key0, KeyCodeMap.keyKeypad0:
                zoomFit(); return .none
            case KeyCodeMap.key1, KeyCodeMap.keyKeypad1:
                zoomActual(); return .none
            case KeyCodeMap.key2, KeyCodeMap.keyKeypad2:
                zoomSelection(); return .none
            default:
                break
            }
        }

        // Tab / Shift+Tab for Eyedropper
        if keyCode == KeyCodeMap.keyTab {
            if let copied = copySampledColor(darkest: modifiers.contains(.shift)) {
                return .copiedColor(copied)
            }
            return .none
        }

        // Delete / Backspace removes selected shape
        if keyCode == KeyCodeMap.keyDelete || keyCode == KeyCodeMap.keyForwardDelete {
            deleteSelected()
            return .none
        }

        // Unmodified keys: Ruler probes & Tool shortcuts
        if modifiers.isEmpty {
            if tool == .ruler {
                switch keyCode {
                case KeyCodeMap.key1: startProbe(.vertical); return .none
                case KeyCodeMap.key2: startProbe(.horizontal); return .none
                case KeyCodeMap.keyLeftArrow: startProbe(.left); return .none
                case KeyCodeMap.keyRightArrow: startProbe(.right); return .none
                case KeyCodeMap.keyUpArrow: startProbe(.up); return .none
                case KeyCodeMap.keyDownArrow: startProbe(.down); return .none
                default: break
                }
            }
            if let targetTool = config.tool(forKeyCode: keyCode) {
                chooseTool(targetTool)
                return .none
            }
        }

        return .none
    }

    public func handleKeyUp(keyCode: UInt32) {
        if probe != .none {
            switch keyCode {
            case KeyCodeMap.key1, KeyCodeMap.key2,
                 KeyCodeMap.keyLeftArrow, KeyCodeMap.keyRightArrow,
                 KeyCodeMap.keyUpArrow, KeyCodeMap.keyDownArrow:
                cancelProbe()
            default:
                break
            }
        }
    }
}
