import Foundation
import AppKit
import CoreGraphics
import VShotCore

// MARK: - Non-Activating Multi-Line Text Banner (560×64, Top-Center, Hover Linger)

final class TextPopupController {
    static let popupWidth: CGFloat = 560
    static let popupHeight: CGFloat = 64
    static let padding: CGFloat = 12
    static let buttonWidth: CGFloat = 190
    static let buttonHeight: CGFloat = 34
    static let lifeInterval: TimeInterval = 8.0
    static let lingerInterval: TimeInterval = 1.0

    private var panel: NSPanel?
    private var timer: Timer?
    private var fullText: String = ""
    private var onJoinLines: ((String) -> Void)?

    func show(text: String, onJoinLines: @escaping (String) -> Void) {
        close()
        self.fullText = text
        self.onJoinLines = onJoinLines

        let screen = MonitorUtils.screenContainingCursor()
        let work = screen.visibleFrame
        let x = work.minX + floor((work.width - Self.popupWidth) / 2.0)
        let y = work.maxY - Self.popupHeight - 6.0
        let frame = NSRect(x: x, y: y, width: Self.popupWidth, height: Self.popupHeight)

        let p = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let view = TextPopupView(frame: NSRect(origin: .zero, size: frame.size), text: text) { [weak self] in
            guard let self = self else { return }
            let joined = TextRecognition.joinedLines(self.fullText)
            self.onJoinLines?(joined)
            self.close()
        }
        p.contentView = view
        p.orderFrontRegardless()
        self.panel = p

        scheduleTimer(interval: Self.lifeInterval)
    }

    func close() {
        timer?.invalidate()
        timer = nil
        if let p = panel {
            p.orderOut(nil)
            p.contentView = nil
            panel = nil
        }
    }

    var isOpen: Bool { panel != nil }

    private func scheduleTimer(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self = self, let p = self.panel else { return }
            if p.frame.contains(NSEvent.mouseLocation) {
                self.scheduleTimer(interval: Self.lingerInterval)
            } else {
                self.close()
            }
        }
    }
}

private final class TextPopupView: NSView {
    private let previewText: String
    private let onClickButton: () -> Void
    private var buttonRect: CGRect

    init(frame: NSRect, text: String, onClickButton: @escaping () -> Void) {
        self.previewText = text
        self.onClickButton = onClickButton
        self.buttonRect = CGRect(
            x: TextPopupController.popupWidth - TextPopupController.padding - TextPopupController.buttonWidth,
            y: (TextPopupController.popupHeight - TextPopupController.buttonHeight) / 2.0,
            width: TextPopupController.buttonWidth,
            height: TextPopupController.buttonHeight
        )
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Outer rounded rect with 1px border (#565656) & fill (#343434)
        let outer = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.setFillColor(ThemeColors.optionsBorder.cgColor())
        ctx.addPath(outer)
        ctx.fillPath()

        let inner = CGPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerWidth: 9, cornerHeight: 9, transform: nil)
        ctx.setFillColor(ThemeColors.options.cgColor())
        ctx.addPath(inner)
        ctx.fillPath()

        // Left preview text (~2 lines wrapped, end ellipsis)
        let textRect = CGRect(
            x: TextPopupController.padding,
            y: TextPopupController.padding,
            width: buttonRect.minX - TextPopupController.padding * 2,
            height: TextPopupController.popupHeight - TextPopupController.padding * 2
        )
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let textAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .regular),
            .foregroundColor: NSColor(cgColor: ThemeColors.toolbarText.cgColor()) ?? .lightGray,
            .paragraphStyle: para
        ]
        NSAttributedString(string: previewText, attributes: textAttrs)
            .draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])

        // Right button (#505050, radius 8)
        let btnPath = CGPath(roundedRect: buttonRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
        ctx.setFillColor(ThemeColors.toolbarActive.cgColor())
        ctx.addPath(btnPath)
        ctx.fillPath()

        let btnPara = NSMutableParagraphStyle()
        btnPara.alignment = .center
        let btnAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: btnPara
        ]
        let btnStr = NSAttributedString(string: "Remover quebras de linha", attributes: btnAttrs)
        let sz = btnStr.size()
        btnStr.draw(in: CGRect(
            x: buttonRect.minX,
            y: buttonRect.minY + (buttonRect.height - sz.height) / 2.0,
            width: buttonRect.width,
            height: sz.height + 2
        ))
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if buttonRect.contains(pt) {
            onClickButton()
        }
    }
}

// MARK: - Lightweight Fallback Toast Banner (Non-Activating, Always Works Even Without .app Bundle)

final class ToastBannerController {
    private var panel: NSPanel?
    private var timer: Timer?

    func show(title: String, body: String, duration: TimeInterval = 3.5) {
        close()
        let width: CGFloat = 340
        let height: CGFloat = 62
        let screen = MonitorUtils.screenContainingCursor()
        let work = screen.visibleFrame
        let frame = NSRect(x: work.maxX - width - 16, y: work.maxY - height - 16, width: width, height: height)

        let p = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let view = ToastView(frame: NSRect(origin: .zero, size: frame.size), title: title, body: body)
        p.contentView = view
        p.orderFrontRegardless()
        self.panel = p

        timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.close()
        }
    }

    func close() {
        timer?.invalidate()
        timer = nil
        if let p = panel {
            p.orderOut(nil)
            p.contentView = nil
            panel = nil
        }
    }
}

private final class ToastView: NSView {
    private let title: String
    private let body: String

    init(frame: NSRect, title: String, body: String) {
        self.title = title
        self.body = body
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let outer = CGPath(roundedRect: bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.setFillColor(ThemeColors.panelBorder.cgColor())
        ctx.addPath(outer)
        ctx.fillPath()

        let inner = CGPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerWidth: 9, cornerHeight: 9, transform: nil)
        ctx.setFillColor(ThemeColors.options.cgColor())
        ctx.addPath(inner)
        ctx.fillPath()

        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white,
            .paragraphStyle: para
        ]
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor(cgColor: ThemeColors.toolbarText.cgColor()) ?? .lightGray,
            .paragraphStyle: para
        ]
        NSAttributedString(string: title, attributes: titleAttrs)
            .draw(in: CGRect(x: 14, y: 11, width: bounds.width - 28, height: 18))
        NSAttributedString(string: body, attributes: bodyAttrs)
            .draw(in: CGRect(x: 14, y: 32, width: bounds.width - 28, height: 20))
    }
}
