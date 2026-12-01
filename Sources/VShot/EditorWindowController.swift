import Foundation
import AppKit
import CoreGraphics
import VShotCore

// MARK: - Resizable, High-Performance macOS Editor Window & Canvas View

final class EditorWindowController: NSWindowController, NSWindowDelegate {
    let state: EditorState
    private let canvasView: EditorCanvasView
    private let saveDirectory: URL
    private let onNotify: (String, String) -> Void
    private let onClosed: (Bool) -> Void // passes final snapEdges state

    private var didClose = false

    init(
        source: CGImage,
        config: Config,
        saveDirectory: URL,
        onNotify: @escaping (String, String) -> Void,
        onClosed: @escaping (Bool) -> Void
    ) {
        self.saveDirectory = saveDirectory
        self.onNotify = onNotify
        self.onClosed = onClosed

        let screen = MonitorUtils.screenContainingCursor()
        let work = screen.visibleFrame
        let open = ViewportMath.editorOpenSize(
            imageW: source.width,
            imageH: source.height,
            workAreaW: Int(work.width),
            workAreaH: Int(work.height),
            titleBarHeight: 28
        )
        let totalH = open.canvasHeight + EditorConstants.toolbarHeight

        self.state = EditorState(
            source: source,
            config: config,
            canvasWidth: open.clientWidth,
            canvasHeight: open.canvasHeight
        )
        self.canvasView = EditorCanvasView(
            frame: NSRect(x: 0, y: 0, width: open.clientWidth, height: totalH),
            state: state
        )

        let winX = work.minX + floor((work.width - CGFloat(open.clientWidth)) / 2.0)
        let winY = work.minY + floor((work.height - CGFloat(totalH + 28)) / 2.0)
        let contentRect = NSRect(x: winX, y: winY, width: CGFloat(open.clientWidth), height: CGFloat(totalH))

        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "VShot — recorte e marque"
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(cgColor: ThemeColors.canvas.cgColor())
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true

        let minW = min(CGFloat(EditorConstants.minClientWidth), work.width)
        let minH = min(CGFloat(EditorConstants.toolbarHeight + EditorConstants.minCanvasHeight), work.height - 28)
        window.contentMinSize = NSSize(width: minW, height: minH)
        window.contentView = canvasView

        super.init(window: window)
        window.delegate = self

        canvasView.onOutcome = { [weak self] outcome in
            self?.handle(outcome: outcome)
        }
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        guard let win = window else { return }
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(canvasView)
    }

    private func handle(outcome: EditorOutcome) {
        switch outcome {
        case .none:
            break
        case .requestCopy:
            if state.typing { state.finishText() }
            if Clipboard.copyImage(state.currentImage) {
                let w = state.currentImage.width
                let h = state.currentImage.height
                closeEditor()
                onNotify("Copiado para a área de transferência", "\(w) x \(h)")
            } else {
                state.status = "Falha ao copiar para a área de transferência"
                state.invalidateToolbar()
                canvasView.needsDisplay = true
            }
        case .requestSave:
            if state.typing { state.finishText() }
            do {
                let savedURL = try Storage.savePNG(state.currentImage, to: saveDirectory)
                closeEditor()
                onNotify("Captura salva", savedURL.lastPathComponent)
            } catch {
                state.status = "Falha ao salvar: \(error.localizedDescription)"
                state.invalidateToolbar()
                canvasView.needsDisplay = true
            }
        case .requestClose:
            closeEditor()
        case .requestColorPanel:
            openColorPanel()
        case .copiedColor(let text):
            _ = Clipboard.copyText(text)
            canvasView.needsDisplay = true
        }
    }

    private func openColorPanel() {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = NSColor(cgColor: state.currentColor.cgColor()) ?? .red
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func colorPanelChanged(_ sender: NSColorPanel) {
        guard let srgb = sender.color.usingColorSpace(.sRGB) else { return }
        let r = UInt8(min(max(Int((srgb.redComponent * 255.0).rounded()), 0), 255))
        let g = UInt8(min(max(Int((srgb.greenComponent * 255.0).rounded()), 0), 255))
        let b = UInt8(min(max(Int((srgb.blueComponent * 255.0).rounded()), 0), 255))
        state.setColor(VColor(r: r, g: g, b: b))
        canvasView.needsDisplay = true
    }

    private func closeEditor() {
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.setAction(nil)
        window?.close()
    }

    // MARK: NSWindowDelegate

    func windowDidResize(_ notification: Notification) {
        guard let content = window?.contentView else { return }
        let sz = content.bounds.size
        state.resizeCanvas(width: Int(sz.width.rounded()), height: Int(sz.height.rounded()))
        canvasView.invalidateCache()
        canvasView.needsDisplay = true
    }

    func windowDidResignKey(_ notification: Notification) {
        if state.probe != .none {
            state.cancelProbe()
            canvasView.needsDisplay = true
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard !didClose else { return }
        didClose = true
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.setAction(nil)
        canvasView.releaseCaches()
        let finalSnap = state.config.snapEdges
        onClosed(finalSnap)
    }
}

// MARK: - Double-Buffered Retina EditorCanvasView (with Native IME Text Input)

final class EditorCanvasView: NSView, NSTextInputClient {
    let state: EditorState
    var onOutcome: ((EditorOutcome) -> Void)?

    private var cachedCanvasImage: CGImage?
    private var cachedBackgroundImage: CGImage?
    private var cachedScale: CGFloat = 1.0
    private var cachedSize: CGSize = .zero
    private var trackingArea: NSTrackingArea?
    private var wheelAccum: CGFloat = 0

    init(frame: NSRect, state: EditorState) {
        self.state = state
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func invalidateCache() {
        cachedCanvasImage = nil
        cachedBackgroundImage = nil
    }

    func releaseCaches() {
        cachedCanvasImage = nil
        cachedBackgroundImage = nil
    }

    // MARK: Drawing (2-Stage Caching: Canvas -> Background+Toolbar -> Overlay+Panels+Picker)

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2.0
        let w = Int(bounds.width.rounded())
        let h = Int(bounds.height.rounded())
        guard w > 0, h > 0 else { return }

        if cachedScale != scale || cachedSize != bounds.size {
            invalidateCache()
            cachedScale = scale
            cachedSize = bounds.size
            state.invalidateCanvas()
        }

        // Stage 1: Rebuild canvas+image cache ONLY when image/zoom/pan/size changed
        if !state.canvasReady || cachedCanvasImage == nil {
            if let imgCtx = makeScaledContext(width: w, height: h, scale: scale) {
                EditorChromeRenderer.drawCanvasAndImage(state: state, in: imgCtx)
                cachedCanvasImage = imgCtx.makeImage()
                state.canvasReady = true
                state.backgroundReady = false
            }
        }

        // Stage 2: Rebuild background+toolbar cache ONLY when toolbar/status/canvas changed
        if !state.backgroundReady || cachedBackgroundImage == nil {
            if let bgCtx = makeScaledContext(width: w, height: h, scale: scale) {
                if let canvasImg = cachedCanvasImage {
                    Renderer.drawImageTopDown(canvasImg, in: CGRect(x: 0, y: 0, width: w, height: h), ctx: bgCtx, interpolation: .none)
                }
                EditorChromeRenderer.drawToolbar(state: state, in: bgCtx)
                cachedBackgroundImage = bgCtx.makeImage()
                state.backgroundReady = true
            }
        }

        // Fast path: blit cached background
        if let bgImg = cachedBackgroundImage {
            Renderer.drawImageTopDown(bgImg, in: CGRect(x: 0, y: 0, width: w, height: h), ctx: ctx, interpolation: .none)
        }

        // Stage 3: Dynamic overlays, floating panels, and eyedropper picker block
        let pickerOnly = state.pickerDirtyOnly && dirtyRect.maxY <= CGFloat(EditorConstants.toolbarHeight + 1)
        state.pickerDirtyOnly = false

        if !pickerOnly {
            EditorChromeRenderer.drawOverlays(state: state, in: ctx)
            EditorChromeRenderer.drawPanels(state: state, in: ctx)
        }
        EditorChromeRenderer.drawPickerBlock(state: state, in: ctx)
    }

    private func makeScaledContext(width: Int, height: Int, scale: CGFloat) -> CGContext? {
        let pw = max(Int((CGFloat(width) * scale).rounded()), 1)
        let ph = max(Int((CGFloat(height) * scale).rounded()), 1)
        guard let ctx = Renderer.makeContext(width: pw, height: ph) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        return ctx
    }

    // MARK: Mouse Events

    private func point(from event: NSEvent) -> VPoint {
        let p = convert(event.locationInWindow, from: nil)
        return VPoint(Int(p.x.rounded()), Int(p.y.rounded()))
    }

    private func requestRedraw() {
        if state.pickerDirtyOnly && state.backgroundReady {
            let r = EditorLayout.pickerBlockRect(width: state.canvasWidth)
            setNeedsDisplay(NSRect(x: r.x - 12, y: 0, width: r.width + 12, height: EditorConstants.toolbarHeight))
        } else {
            needsDisplay = true
        }
    }

    private func applyCursor(at p: VPoint) {
        switch state.cursorAt(p) {
        case .arrow:      NSCursor.arrow.set()
        case .crosshair:  NSCursor.crosshair.set()
        case .iBeam:      NSCursor.iBeam.set()
        case .openHand:   NSCursor.openHand.set()
        case .closedHand: NSCursor.closedHand.set()
        case .move:       NSCursor.closedHand.set()
        case .resizeNS:   NSCursor.resizeUpDown.set()
        case .resizeEW:   NSCursor.resizeLeftRight.set()
        case .resizeNWSE, .resizeNESW: NSCursor.crosshair.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = point(from: event)
        let shift = event.modifierFlags.contains(.shift)
        let outcome: EditorOutcome
        if event.clickCount == 2 {
            outcome = state.doubleClick(at: p)
        } else {
            outcome = state.mouseDown(at: p, shift: shift)
        }
        applyCursor(at: p)
        needsDisplay = true
        if outcome != .none { onOutcome?(outcome) }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(from: event)
        state.mouseMove(at: p, shift: event.modifierFlags.contains(.shift))
        applyCursor(at: p)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let p = point(from: event)
        state.mouseUp(at: p, shift: event.modifierFlags.contains(.shift))
        applyCursor(at: p)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let p = point(from: event)
        state.mouseMove(at: p, shift: event.modifierFlags.contains(.shift))
        applyCursor(at: p)
        requestRedraw()
    }

    override func mouseExited(with event: NSEvent) {
        state.mouseLeave()
        NSCursor.arrow.set()
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = point(from: event)
        state.rightMouseDown(at: p)
        applyCursor(at: p)
    }

    override func rightMouseDragged(with event: NSEvent) {
        let p = point(from: event)
        state.mouseMove(at: p, shift: event.modifierFlags.contains(.shift))
        needsDisplay = true
    }

    override func rightMouseUp(with event: NSEvent) {
        state.rightMouseUp()
        applyCursor(at: point(from: event))
    }

    override func scrollWheel(with event: NSEvent) {
        let p = point(from: event)
        let steps: Int
        if event.hasPreciseScrollingDeltas {
            wheelAccum += event.scrollingDeltaY
            let threshold: CGFloat = 18.0
            if abs(wheelAccum) >= threshold {
                steps = Int((wheelAccum / threshold).rounded(.towardZero))
                wheelAccum -= CGFloat(steps) * threshold
            } else {
                return
            }
        } else {
            if event.scrollingDeltaY == 0 { return }
            steps = event.scrollingDeltaY > 0 ? 1 : -1
        }
        let ctrl = event.modifierFlags.contains(.control) || event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        state.mouseWheel(deltaSteps: steps, ctrl: ctrl, shift: shift, at: p)
        needsDisplay = true
    }

    // MARK: Keyboard & Native IME (Dead Keys / Accents)

    private static func mapModifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var m: KeyModifiers = []
        if flags.contains(.control) { m.insert(.ctrl) }
        if flags.contains(.shift)   { m.insert(.shift) }
        if flags.contains(.option)  { m.insert(.alt) }
        if flags.contains(.command) { m.insert(.cmd) }
        return m
    }

    override func keyDown(with event: NSEvent) {
        let mods = Self.mapModifiers(event.modifierFlags)
        let code = UInt32(event.keyCode)

        if state.typing {
            // Check special control keys first
            if code == KeyCodeMap.keyEscape ||
               code == KeyCodeMap.keyDelete ||
               (code == KeyCodeMap.keyReturn && (mods.contains(.cmd) || mods.contains(.ctrl))) ||
               mods.contains(.cmd) || mods.contains(.ctrl) {
                let outcome = state.handleKeyDown(keyCode: code, modifiers: mods)
                needsDisplay = true
                if outcome != .none { onOutcome?(outcome) }
                return
            }
            if code == KeyCodeMap.keyReturn {
                state.insertTypedString("\n")
                needsDisplay = true
                return
            }
            // Route through macOS IME so dead keys (´, ~, ^, `, ¨) compose Portuguese accents natively!
            interpretKeyEvents([event])
            needsDisplay = true
            return
        }

        let outcome = state.handleKeyDown(keyCode: code, modifiers: mods)
        applyCursor(at: state.lastCursor)
        needsDisplay = true
        if outcome != .none { onOutcome?(outcome) }
    }

    override func keyUp(with event: NSEvent) {
        state.handleKeyUp(keyCode: UInt32(event.keyCode))
        needsDisplay = true
    }

    // MARK: NSTextInputClient (Minimal IME Composition Support)

    private var markedText: String = ""

    func insertText(_ string: Any, replacementRange: NSRange) {
        markedText = ""
        let str: String
        if let s = string as? String {
            str = s
        } else if let a = string as? NSAttributedString {
            str = a.string
        } else {
            return
        }
        state.insertTypedString(str)
        needsDisplay = true
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let s = string as? String {
            markedText = s
        } else if let a = string as? NSAttributedString {
            markedText = a.string
        }
    }

    func unmarkText() {
        markedText = ""
    }

    func selectedRange() -> NSRange { NSRange(location: state.typed.utf16.count, length: 0) }
    func markedRange() -> NSRange {
        markedText.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: state.typed.utf16.count, length: markedText.utf16.count)
    }
    func hasMarkedText() -> Bool { !markedText.isEmpty }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let box = state.toClient(state.typedArea)
        let local = NSRect(x: box.x, y: box.y, width: box.width, height: box.height)
        return window?.convertToScreen(convert(local, to: nil)) ?? .zero
    }
    func characterIndex(for point: NSPoint) -> Int { 0 }
}
