import Foundation
import AppKit
import ServiceManagement
import UserNotifications
import VShotCore

// MARK: - Startup Permissions & Hotkey Conflict Readiness Guide

final class ReadinessWindowController: NSWindowController, NSWindowDelegate {
    private var getConfig: () -> Config
    private let onOpenSettings: () -> Void
    private let onClosed: () -> Void

    private var refreshTimer: Timer?
    private var didClose = false
    private var notificationStatus: UNAuthorizationStatus = .notDetermined

    // Card views
    private let screenCard = ReadinessCardView(title: "Gravação de Tela (Obrigatório)")
    private let loginCard = ReadinessCardView(title: "Abrir no Início da Sessão e 2º Plano")
    private let hotkeysCard = ReadinessCardView(title: "Atalhos Globais sem Conflito")
    private let notifCard = ReadinessCardView(title: "Notificações do macOS (Opcional)")
    private let summaryLabel = NSTextField(labelWithString: "")

    init(
        getConfig: @escaping () -> Config,
        onOpenSettings: @escaping () -> Void,
        onClosed: @escaping () -> Void
    ) {
        self.getConfig = getConfig
        self.onOpenSettings = onOpenSettings
        self.onClosed = onClosed

        let width: CGFloat = 640
        let height: CGFloat = 500
        let screen = MonitorUtils.screenContainingCursor()
        let work = screen.visibleFrame
        let rect = NSRect(
            x: work.midX - width / 2,
            y: work.midY - height / 2,
            width: width,
            height: height
        )

        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Permissões e Atalhos do VShot"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        window.delegate = self

        buildUI(in: window)
        refreshAll()
        startLiveRefresh()
    }

    required init?(coder: NSCoder) { nil }

    static func needsAttention(config: Config) -> Bool {
        if !CaptureEngine.hasPermission() { return true }
        if config.autostart && Autostart.isAppBundle && Autostart.status != .enabled { return true }
        if !HotKeyManager.systemConflicts(for: config).isEmpty { return true }
        return false
    }

    func present() {
        refreshAll()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - UI Construction

    private func buildUI(in window: NSWindow) {
        let root = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = root

        let headerTitle = NSTextField(labelWithString: "Verificação Inicial do VShot")
        headerTitle.font = NSFont.systemFont(ofSize: 18, weight: .bold)
        headerTitle.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(headerTitle)

        let headerSub = NSTextField(wrappingLabelWithString: "Para funcionar sem bloqueios no macOS, confira as permissões e atalhos abaixo. A lista atualiza automaticamente assim que você permitir nos Ajustes do Sistema.")
        headerSub.font = NSFont.systemFont(ofSize: 12)
        headerSub.textColor = .secondaryLabelColor
        headerSub.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(headerSub)

        let stack = NSStackView(views: [screenCard, loginCard, hotkeysCard, notifCard])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        summaryLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(summaryLabel)

        let recheckBtn = NSButton(title: "Verificar novamente", target: self, action: #selector(recheckClicked))
        recheckBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(recheckBtn)

        let settingsBtn = NSButton(title: "Configurações…", target: self, action: #selector(settingsClicked))
        settingsBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(settingsBtn)

        let doneBtn = NSButton(title: "Concluir", target: self, action: #selector(doneClicked))
        doneBtn.keyEquivalent = "\r"
        doneBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(doneBtn)

        NSLayoutConstraint.activate([
            headerTitle.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            headerTitle.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            headerTitle.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            headerSub.topAnchor.constraint(equalTo: headerTitle.bottomAnchor, constant: 4),
            headerSub.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            headerSub.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            stack.topAnchor.constraint(equalTo: headerSub.bottomAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            screenCard.widthAnchor.constraint(equalTo: stack.widthAnchor),
            loginCard.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hotkeysCard.widthAnchor.constraint(equalTo: stack.widthAnchor),
            notifCard.widthAnchor.constraint(equalTo: stack.widthAnchor),

            summaryLabel.topAnchor.constraint(greaterThanOrEqualTo: stack.bottomAnchor, constant: 12),
            summaryLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            summaryLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            summaryLabel.bottomAnchor.constraint(equalTo: doneBtn.topAnchor, constant: -10),

            recheckBtn.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            recheckBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),

            settingsBtn.leadingAnchor.constraint(equalTo: recheckBtn.trailingAnchor, constant: 8),
            settingsBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),

            doneBtn.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            doneBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            doneBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 92)
        ])
    }

    // MARK: - Live Check Logic

    private func startLiveRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshAll()
        }
    }

    func refreshAll() {
        let cfg = getConfig()
        var pendingCount = 0

        // 1. Screen Recording
        let hasScreen = CaptureEngine.hasPermission()
        if hasScreen {
            screenCard.configure(
                state: .ok,
                detail: "Permissão concedida — capturas de tela, área, editor e OCR prontos.",
                primaryTitle: nil,
                primaryAction: nil
            )
        } else {
            pendingCount += 1
            screenCard.configure(
                state: .warning,
                detail: "Necessária para capturar telas, áreas, editor e OCR. Ative o VShot em Privacidade e Segurança → Gravação de Tela.",
                primaryTitle: "Permitir…",
                primaryAction: { Self.openScreenRecordingSettings() }
            )
        }

        // 2. Login Item & Background Activity
        if !cfg.autostart {
            loginCard.configure(
                state: .info,
                detail: "Início automático está desativado nas configurações do VShot.",
                primaryTitle: "Abrir Itens de Início",
                primaryAction: { Autostart.openLoginItemsSettings() }
            )
        } else if !Autostart.isAppBundle {
            loginCard.configure(
                state: .info,
                detail: "Executando fora do pacote VShot.app — instale em Aplicativos para ativar o início na sessão.",
                primaryTitle: nil,
                primaryAction: nil
            )
        } else {
            switch Autostart.status {
            case .enabled:
                loginCard.configure(
                    state: .ok,
                    detail: "VShot.app está autorizado em Abrir no Início da Sessão e em 2º plano.",
                    primaryTitle: nil,
                    primaryAction: nil
                )
            case .requiresApproval:
                pendingCount += 1
                loginCard.configure(
                    state: .warning,
                    detail: "Aguardando sua aprovação em Ajustes do Sistema → Geral → Itens de Início e Extensões.",
                    primaryTitle: "Abrir Itens de Início",
                    primaryAction: { Autostart.openLoginItemsSettings() }
                )
            default:
                pendingCount += 1
                loginCard.configure(
                    state: .warning,
                    detail: "Ainda não registrado para iniciar com a sessão. Clique para registrar ou abrir os Itens de Início.",
                    primaryTitle: "Ativar Agora",
                    primaryAction: { [weak self] in
                        try? Autostart.apply(enabled: true)
                        if Autostart.status != .enabled {
                            Autostart.openLoginItemsSettings()
                        }
                        self?.refreshAll()
                    }
                )
            }
        }

        // 3. Global Hotkey Conflicts
        let conflicts = HotKeyManager.systemConflicts(for: cfg)
        if conflicts.isEmpty {
            let keys = "\(cfg.captureScreen.displayString), \(cfg.captureRegion.displayString), \(cfg.captureEditor.displayString), \(cfg.captureText.displayString)"
            hotkeysCard.configure(
                state: .ok,
                detail: "Nenhum conflito com atalhos ativos do macOS (\(keys)).",
                primaryTitle: nil,
                primaryAction: nil
            )
        } else {
            pendingCount += 1
            let list = conflicts.map { "• \($0.detailedLine)" }.joined(separator: "\n")
            hotkeysCard.configure(
                state: .warning,
                detail: "Ajustes do Sistema → Teclado → Atalhos de Teclado:\n\(list)\nDesmarque na categoria indicada acima ou troque no VShot.",
                primaryTitle: "Atalhos do macOS",
                primaryAction: { HotKeyManager.openKeyboardShortcutsSettings() },
                secondaryTitle: "Trocar no VShot",
                secondaryAction: { [weak self] in self?.onOpenSettings() }
            )
        }

        // 4. Notifications (optional)
        updateNotificationCard()
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if self.notificationStatus != settings.authorizationStatus {
                        self.notificationStatus = settings.authorizationStatus
                        self.updateNotificationCard()
                    }
                }
            }
        }

        // Summary line
        if pendingCount == 0 {
            summaryLabel.textColor = .systemGreen
            summaryLabel.stringValue = "✓ Tudo pronto! O VShot já pode capturar telas e iniciar com o macOS."
        } else {
            summaryLabel.textColor = .systemOrange
            let plural = pendingCount == 1 ? "1 item precisa" : "\(pendingCount) itens precisam"
            summaryLabel.stringValue = "⚠ \(plural) de atenção para funcionamento completo."
        }

        resizeToFitContent()
    }

    private func resizeToFitContent() {
        guard let window = window, let root = window.contentView else { return }
        root.layoutSubtreeIfNeeded()
        let targetHeight = max(500, ceil(root.fittingSize.height))
        let currentContentHeight = window.contentRect(forFrameRect: window.frame).height
        guard abs(targetHeight - currentContentHeight) > 1 else { return }
        let delta = targetHeight - currentContentHeight
        var frame = window.frame
        frame.origin.y -= delta
        frame.size.height += delta
        window.setFrame(frame, display: true)
    }

    private func updateNotificationCard() {
        switch notificationStatus {
        case .authorized, .provisional:
            notifCard.configure(
                state: .ok,
                detail: "Notificações nativas do macOS autorizadas.",
                primaryTitle: nil,
                primaryAction: nil
            )
        case .notDetermined:
            notifCard.configure(
                state: .info,
                detail: "Opcional — se não permitir, o VShot exibe avisos discretos próprios.",
                primaryTitle: "Permitir",
                primaryAction: { [weak self] in
                    guard Bundle.main.bundleIdentifier != nil else { return }
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
                        DispatchQueue.main.async { self?.refreshAll() }
                    }
                }
            )
        default:
            notifCard.configure(
                state: .info,
                detail: "Desativadas nos Ajustes (o VShot usa avisos discretos próprios no topo da tela).",
                primaryTitle: "Abrir Ajustes",
                primaryAction: { Self.openNotificationsSettings() }
            )
        }
    }

    // MARK: - macOS System Settings Deep Links

    static func openScreenRecordingSettings() {
        CaptureEngine.requestPermission()
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    static func openNotificationsSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    // MARK: - Actions & Delegate

    @objc private func recheckClicked() {
        refreshAll()
    }

    @objc private func settingsClicked() {
        onOpenSettings()
    }

    @objc private func doneClicked() {
        window?.close()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshAll()
    }

    func windowWillClose(_ notification: Notification) {
        guard !didClose else { return }
        didClose = true
        refreshTimer?.invalidate()
        refreshTimer = nil
        onClosed()
    }
}

// MARK: - Clean Layer-Backed Readiness Card View

private final class ReadinessCardView: NSView {
    enum State { case ok, warning, info }

    private let badgeLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private let primaryBtn = NSButton(title: "", target: nil, action: nil)
    private let secondaryBtn = NSButton(title: "", target: nil, action: nil)
    private let buttonsStack = NSStackView()

    private var primaryHandler: (() -> Void)?
    private var secondaryHandler: (() -> Void)?

    init(title: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = NSFont.systemFont(ofSize: 15, weight: .bold)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)

        titleLabel.stringValue = title
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        detailLabel.font = NSFont.systemFont(ofSize: 11.5)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byWordWrapping
        detailLabel.maximumNumberOfLines = 0
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textStack = NSStackView(views: [titleLabel, detailLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        primaryBtn.controlSize = .small
        primaryBtn.bezelStyle = .rounded
        primaryBtn.target = self
        primaryBtn.action = #selector(primaryTapped)
        primaryBtn.setContentHuggingPriority(.required, for: .horizontal)

        secondaryBtn.controlSize = .small
        secondaryBtn.bezelStyle = .rounded
        secondaryBtn.target = self
        secondaryBtn.action = #selector(secondaryTapped)
        secondaryBtn.setContentHuggingPriority(.required, for: .horizontal)

        buttonsStack.orientation = .vertical
        buttonsStack.alignment = .trailing
        buttonsStack.spacing = 4
        buttonsStack.translatesAutoresizingMaskIntoConstraints = false
        buttonsStack.addArrangedSubview(primaryBtn)
        buttonsStack.addArrangedSubview(secondaryBtn)
        buttonsStack.setContentHuggingPriority(.required, for: .horizontal)
        buttonsStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        addSubview(badgeLabel)
        addSubview(textStack)
        addSubview(buttonsStack)

        NSLayoutConstraint.activate([
            badgeLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            badgeLabel.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            badgeLabel.widthAnchor.constraint(equalToConstant: 20),

            textStack.leadingAnchor.constraint(equalTo: badgeLabel.trailingAnchor, constant: 8),
            textStack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            textStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            textStack.trailingAnchor.constraint(equalTo: buttonsStack.leadingAnchor, constant: -12),

            buttonsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            buttonsStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 64)
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(
        state: State,
        detail: String,
        primaryTitle: String?,
        primaryAction: (() -> Void)?,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil
    ) {
        switch state {
        case .ok:
            badgeLabel.stringValue = "✓"
            badgeLabel.textColor = .systemGreen
            layer?.borderColor = NSColor.systemGreen.withAlphaComponent(0.45).cgColor
            layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.08).cgColor
        case .warning:
            badgeLabel.stringValue = "!"
            badgeLabel.textColor = .systemOrange
            layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.70).cgColor
            layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.12).cgColor
        case .info:
            badgeLabel.stringValue = "i"
            badgeLabel.textColor = .secondaryLabelColor
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35).cgColor
        }

        detailLabel.stringValue = detail

        primaryHandler = primaryAction
        if let pt = primaryTitle {
            primaryBtn.title = pt
            primaryBtn.isHidden = false
        } else {
            primaryBtn.isHidden = true
        }

        secondaryHandler = secondaryAction
        if let st = secondaryTitle {
            secondaryBtn.title = st
            secondaryBtn.isHidden = false
        } else {
            secondaryBtn.isHidden = true
        }

        buttonsStack.isHidden = primaryBtn.isHidden && secondaryBtn.isHidden
    }

    @objc private func primaryTapped() { primaryHandler?() }
    @objc private func secondaryTapped() { secondaryHandler?() }
}
