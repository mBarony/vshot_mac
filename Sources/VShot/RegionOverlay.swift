import Foundation
import AppKit
import CoreGraphics
import VShotCore

// MARK: - Frozen Multi-Monitor Region Selection Overlay

final class RegionOverlayController {
    private let frozen: FrozenCapture
    private var windows: [OverlayWindow] = []
    private var views: [OverlayView] = []
    private var onComplete: ((CGRect?) -> Void)?

    private var dragging = false
    private var originGlobal: CGPoint = .zero
    private var currentGlobal: CGPoint = .zero
    private var finished = false

    init(frozen: FrozenCapture) {
        self.frozen = frozen
    }

    func begin(completion: @escaping (CGRect?) -> Void) {
        self.onComplete = completion

        for display in frozen.displays {
            let win = OverlayWindow(
                contentRect: display.framePoints,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.level = .screenSaver
            win.isOpaque = true
            win.hasShadow = false
            win.backgroundColor = .black
            win.ignoresMouseEvents = false
            win.acceptsMouseMovedEvents = true
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            win.onCancel = { [weak self] in self?.finish(cancelled: true) }

            let view = OverlayView(
                frame: NSRect(origin: .zero, size: display.framePoints.size),
                display: display,
                controller: self
            )
            win.contentView = view
            win.makeKeyAndOrderFront(nil)
            windows.append(win)
            views.append(view)
        }

        NSApp.activate(ignoringOtherApps: true)
        if let underCursor = windows.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? windows.first {
            underCursor.makeKeyAndOrderFront(nil)
            underCursor.makeFirstResponder(underCursor.contentView)
        }
        NSCursor.crosshair.push()
    }

    var currentSelectionGlobal: CGRect? {
        guard dragging else { return nil }
        let minX = min(originGlobal.x, currentGlobal.x)
        let minY = min(originGlobal.y, currentGlobal.y)
        let maxX = max(originGlobal.x, currentGlobal.x)
        let maxY = max(originGlobal.y, currentGlobal.y)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    fileprivate func handleMouseDown(globalPoint: CGPoint) {
        dragging = true
        originGlobal = globalPoint
        currentGlobal = globalPoint
        redrawAll()
    }

    fileprivate func handleMouseDragged(globalPoint: CGPoint) {
        guard dragging else { return }
        currentGlobal = globalPoint
        redrawAll()
    }

    fileprivate func handleMouseUp(globalPoint: CGPoint) {
        guard dragging else { return }
        currentGlobal = globalPoint
        let dx = abs(currentGlobal.x - originGlobal.x)
        let dy = abs(currentGlobal.y - originGlobal.y)
        if dx < 1.0 || dy < 1.0 {
            finish(cancelled: true)
        } else {
            finish(cancelled: false)
        }
    }

    fileprivate func handleCancel() {
        finish(cancelled: true)
    }

    private func redrawAll() {
        for v in views {
            v.needsDisplay = true
        }
    }

    private func finish(cancelled: Bool) {
        guard !finished else { return }
        finished = true
        NSCursor.pop()

        let result: CGRect? = cancelled ? nil : currentSelectionGlobal
        for w in windows {
            w.orderOut(nil)
            w.contentView = nil
        }
        windows.removeAll()
        views.removeAll()

        let cb = onComplete
        onComplete = nil
        cb?(result)
    }
}

private final class OverlayWindow: NSWindow {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(KeyCodeMap.keyEscape) {
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }
}

private final class OverlayView: NSView {
    private let display: FrozenDisplay
    private weak var controller: RegionOverlayController?

    init(frame: NSRect, display: FrozenDisplay, controller: RegionOverlayController) {
        self.display = display
        self.controller = controller
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // Draw original frozen display image
        ctx.draw(display.image, in: bounds)

        // Overlay black dimming at alpha 110/255 (~43.1%) everywhere OUTSIDE selection
        let shadeAlpha: CGFloat = 110.0 / 255.0
        ctx.saveGState()
        if let selGlobal = controller?.currentSelectionGlobal {
            let localSel = CGRect(
                x: selGlobal.minX - display.framePoints.minX,
                y: selGlobal.minY - display.framePoints.minY,
                width: selGlobal.width,
                height: selGlobal.height
            ).intersection(bounds)

            if !localSel.isNull && localSel.width > 0 && localSel.height > 0 {
                let path = CGMutablePath()
                path.addRect(bounds)
                path.addRect(localSel)
                ctx.addPath(path)
                ctx.clip(using: .evenOdd)
                ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: shadeAlpha))
                ctx.fill(bounds)
                ctx.restoreGState()

                // Crisp 1px white border inside selection bounds
                ctx.saveGState()
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                ctx.setLineWidth(1.0)
                ctx.stroke(localSel.insetBy(dx: 0.5, dy: 0.5))
                ctx.restoreGState()
                return
            }
        }

        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: shadeAlpha))
        ctx.fill(bounds)
        ctx.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        controller?.handleMouseDown(globalPoint: NSEvent.mouseLocation)
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.handleMouseDragged(globalPoint: NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        controller?.handleMouseUp(globalPoint: NSEvent.mouseLocation)
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.handleCancel()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(KeyCodeMap.keyEscape) {
            controller?.handleCancel()
            return
        }
        super.keyDown(with: event)
    }
}
