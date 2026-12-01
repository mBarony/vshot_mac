import Foundation
import AppKit
import VShotCore

// MARK: - macOS Menu Bar Status Item (Tray)

final class TrayController: NSObject {
    private let statusItem: NSStatusItem
    private let menu: NSMenu

    var onCaptureScreen: (() -> Void)?
    var onCaptureRegion: (() -> Void)?
    var onCaptureEditor: (() -> Void)?
    var onCaptureText: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenReadiness: (() -> Void)?
    var onQuit: (() -> Void)?

    private var lastClickTime: TimeInterval = 0

    override init() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.menu = NSMenu()
        super.init()

        setupIcon()
        setupMenu()
    }

    private func setupIcon() {
        guard let button = statusItem.button else { return }
        button.image = Self.makeTemplateCameraIcon()
        button.target = self
        button.action = #selector(statusButtonClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func setupMenu() {
        let items: [(String, Selector)] = [
            ("Capturar tela", #selector(actScreen)),
            ("Capturar área", #selector(actRegion)),
            ("Capturar e editar", #selector(actEditor)),
            ("Capturar texto", #selector(actText))
        ]
        for (title, sel) in items {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Configurações…", action: #selector(actSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)

        let readiness = NSMenuItem(title: "Permissões e atalhos…", action: #selector(actReadiness), keyEquivalent: "")
        readiness.target = self
        menu.addItem(readiness)

        let quit = NSMenuItem(title: "Sair", action: #selector(actQuit), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
    }

    func updateTooltip(_ config: Config) {
        statusItem.button?.toolTip = config.trayTooltip
    }

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            showMenu()
            return
        }
        if event.type == .leftMouseUp {
            let now = Date.timeIntervalSinceReferenceDate
            if event.clickCount == 2 || (now - lastClickTime) < 0.35 {
                lastClickTime = 0
                onCaptureScreen?()
                return
            }
            lastClickTime = now
        }
        showMenu()
    }

    private func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func actScreen()   { onCaptureScreen?() }
    @objc private func actRegion()   { onCaptureRegion?() }
    @objc private func actEditor()   { onCaptureEditor?() }
    @objc private func actText()     { onCaptureText?() }
    @objc private func actSettings()  { onOpenSettings?() }
    @objc private func actReadiness() { onOpenReadiness?() }
    @objc private func actQuit()      { onQuit?() }

    /// Crisp 18x18 monochrome template camera icon (adapts automatically to Light & Dark macOS Menu Bar).
    private static func makeTemplateCameraIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Camera body
            let body = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 3.0, width: 15.0, height: 10.5), xRadius: 2.5, yRadius: 2.5)
            body.lineWidth = 1.5
            body.stroke()

            // Top viewfinder hump
            let hump = NSBezierPath()
            hump.move(to: NSPoint(x: 5.5, y: 13.5))
            hump.line(to: NSPoint(x: 6.8, y: 15.6))
            hump.line(to: NSPoint(x: 11.2, y: 15.6))
            hump.line(to: NSPoint(x: 12.5, y: 13.5))
            hump.lineWidth = 1.5
            hump.lineJoinStyle = .round
            hump.stroke()

            // Center lens
            let lens = NSBezierPath(ovalIn: NSRect(x: 6.2, y: 5.4, width: 5.6, height: 5.6))
            lens.lineWidth = 1.5
            lens.stroke()

            return true
        }
        img.isTemplate = true
        return img
    }
}
