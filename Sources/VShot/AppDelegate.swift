import Foundation
import AppKit
import UserNotifications
import VShotCore

// MARK: - Main Application Delegate & Resident Lifecycle

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config: Config = .default
    private var configDirectory: URL!
    private var configURL: URL!
    private var defaultPicturesDirectory: URL!

    private var tray: TrayController!
    private var hotkeys: HotKeyManager!
    private let textPopup = TextPopupController()
    private let toastBanner = ToastBannerController()

    private var activeOverlay: RegionOverlayController?
    private var activeEditor: EditorWindowController?
    private var activeSettings: SettingsWindowController?
    private var activeReadiness: ReadinessWindowController?
    private var busy = false

    // Zero-CPU-wakeup kqueue file watcher + fallback timestamp check
    private var configWatcher: DispatchSourceFileSystemObject?
    private var configFD: Int32 = -1
    private var lastConfigMTime: Date?
    private var fallbackTimer: Timer?
    private var notificationsAuthorized = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // Menu-bar resident only, zero Dock icon

        configDirectory = resolveConfigDirectory()
        defaultPicturesDirectory = Config.standardPicturesDirectory
        configURL = configDirectory.appendingPathComponent("vshot.conf")

        migrateLegacyConfigIfNeeded()

        setupNotifications()
        loadInitialConfig()

        tray = TrayController()
        tray.updateTooltip(config)
        tray.onCaptureScreen = { [weak self] in self?.captureScreen() }
        tray.onCaptureRegion = { [weak self] in self?.captureRegion() }
        tray.onCaptureEditor = { [weak self] in self?.captureToEditor() }
        tray.onCaptureText   = { [weak self] in self?.captureText() }
        tray.onOpenSettings  = { [weak self] in self?.openSettings() }
        tray.onOpenReadiness = { [weak self] in self?.openReadiness() }
        tray.onQuit          = { NSApp.terminate(nil) }

        hotkeys = HotKeyManager { [weak self] id in
            guard let self = self else { return }
            switch id {
            case .screen: self.captureScreen()
            case .region: self.captureRegion()
            case .editor: self.captureToEditor()
            case .text:   self.captureText()
            }
        }

        do {
            try hotkeys.registerAll(config: config)
        } catch {
            HotKeyManager.openKeyboardShortcutsSettings()
            let conflicts = HotKeyManager.systemConflicts(for: config)
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Conflito de teclas de atalho no VShot"
            if !conflicts.isEmpty {
                let list = conflicts.map { "• \($0.detailedLine)" }.joined(separator: "\n")
                alert.informativeText = """
                \(error.localizedDescription).

                Conflitos encontrados com atalhos ativos do macOS:
                \(list)

                Abra Ajustes do Sistema → Teclado → Atalhos de Teclado, selecione a categoria indicada acima e desmarque os atalhos conflitantes, ou troque as teclas nas Configurações do VShot.
                """
            } else {
                alert.informativeText = "\(error.localizedDescription).\n\nOs Ajustes de Atalhos de Teclado do macOS foram abertos (Ajustes do Sistema → Teclado → Atalhos de Teclado) para que você desabilite o atalho conflitante, ou troque o atalho nas Configurações do VShot."
            }
            alert.addButton(withTitle: "Abrir Configurações")
            alert.addButton(withTitle: "Sair")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                startWatchingConfig()
                openSettings()
                return
            }
            NSApp.terminate(nil)
            return
        }

        startWatchingConfig()
        // Run startup readiness check (Screen Recording, Login Item/Background, and macOS Hotkey Conflicts)
        // on next runloop turn; only opens the guide window when user action is actually needed.
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if ReadinessWindowController.needsAttention(config: self.config) {
                self.openReadiness()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopWatchingConfig()
        hotkeys?.unregisterAll()
        textPopup.close()
        toastBanner.close()
    }

    // MARK: Standard macOS Config Directory & Migration

    private func resolveConfigDirectory() -> URL {
        let dir = Config.standardConfigDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func migrateLegacyConfigIfNeeded() {
        guard !FileManager.default.fileExists(atPath: configURL.path) else { return }
        // Check legacy config next to VShot.app (e.g. from earlier local build runs)
        let bundleURL = Bundle.main.bundleURL
        let appParent = (bundleURL.pathExtension == "app")
            ? bundleURL.deletingLastPathComponent()
            : URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()

        let candidates = [
            appParent.appendingPathComponent("vshot.conf"),
            appParent.appendingPathComponent("vshot.ini"),
            configDirectory.appendingPathComponent("vshot.ini")
        ]
        for candidate in candidates {
            if candidate != configURL, FileManager.default.fileExists(atPath: candidate.path) {
                try? FileManager.default.copyItem(at: candidate, to: configURL)
                return
            }
        }
    }

    private func loadInitialConfig() {
        var configRead = true
        if !FileManager.default.fileExists(atPath: configURL.path) {
            try? config.serialize().write(to: configURL, atomically: true, encoding: .utf8)
        } else {
            do {
                let raw = try String(contentsOf: configURL, encoding: .utf8)
                config = try Config.parse(raw)
            } catch {
                configRead = false
                config = .default
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "VShot"
                alert.informativeText = "O arquivo vshot.conf tem um erro — \(error.localizedDescription). Valem as configurações de fábrica até ele ser corrigido."
                alert.runModal()
            }
        }
        lastConfigMTime = fileMTime(configURL)

        if configRead {
            do {
                try Autostart.apply(enabled: config.autostart)
            } catch {
                notify(title: "VShot", body: error.localizedDescription)
            }
        }
    }

    private func fileMTime(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    private func startWatchingConfig() {
        attachKqueueWatcher()
        // Lightweight fallback check every 2s handles editors that recreate/replace the file via atomic rename
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.checkConfigChanged()
        }
        fallbackTimer?.tolerance = 0.5
    }

    private func attachKqueueWatcher() {
        stopKqueueWatcher()
        let fd = open(configURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        configFD = fd
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            guard let self = self else { return }
            let flags = source.data
            self.checkConfigChanged()
            if flags.contains(.rename) || flags.contains(.delete) {
                self.attachKqueueWatcher()
            }
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        source.resume()
        configWatcher = source
    }

    private func stopKqueueWatcher() {
        configWatcher?.cancel()
        configWatcher = nil
        configFD = -1
    }

    private func stopWatchingConfig() {
        stopKqueueWatcher()
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    private func checkConfigChanged() {
        let mtime = fileMTime(configURL)
        if mtime == nil {
            // Recreate default file if deleted
            try? Config.default.serialize().write(to: configURL, atomically: true, encoding: .utf8)
            lastConfigMTime = fileMTime(configURL)
            attachKqueueWatcher()
            return
        }
        guard mtime != lastConfigMTime else { return }
        lastConfigMTime = mtime
        reloadConfig()
    }

    private func reloadConfig() {
        let newCfg: Config
        do {
            let raw = try String(contentsOf: configURL, encoding: .utf8)
            newCfg = try Config.parse(raw)
        } catch {
            notify(title: "Configuração com erro", body: error.localizedDescription)
            return
        }

        let oldCfg = config
        hotkeys.unregisterAll()
        do {
            try hotkeys.registerAll(config: newCfg)
        } catch {
            try? hotkeys.registerAll(config: oldCfg)
            HotKeyManager.openKeyboardShortcutsSettings()
            notify(title: "Configuração com erro", body: "\(error.localizedDescription). Os atalhos anteriores continuam valendo.")
            return
        }

        config = newCfg
        tray.updateTooltip(config)
        do {
            try Autostart.apply(enabled: config.autostart)
        } catch {
            notify(title: "VShot", body: error.localizedDescription)
            return
        }

        let conflicts = HotKeyManager.systemConflicts(for: config)
        if !conflicts.isEmpty {
            checkAndHandleSystemHotKeyConflicts(config: config)
        } else {
            notify(title: "Configurações aplicadas", body: config.trayTooltip)
        }
    }

    private func checkAndHandleSystemHotKeyConflicts(config: Config) {
        let conflicts = HotKeyManager.systemConflicts(for: config)
        guard !conflicts.isEmpty else { return }

        // Open macOS Keyboard Shortcuts settings immediately so the user can disable conflicting shortcuts
        HotKeyManager.openKeyboardShortcutsSettings()

        let list = conflicts
            .map { "• \($0.detailedLine)" }
            .joined(separator: "\n")

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Conflito com atalhos do macOS"
        alert.informativeText = """
        Os seguintes atalhos do VShot estão em conflito com atalhos ativos do macOS:

        \(list)

        Abra Ajustes do Sistema → Teclado → Atalhos de Teclado, selecione a categoria indicada acima (ex.: Capturas de Tela) e desmarque os itens em conflito — ou abra as Configurações do VShot para escolher outras teclas.
        """
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Abrir Ajustes de Atalhos")
        alert.addButton(withTitle: "Abrir Configurações")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            HotKeyManager.openKeyboardShortcutsSettings()
        } else if response == .alertThirdButtonReturn {
            openSettings()
        }
    }

    private func persistSnapEdges(_ snap: Bool) {
        guard snap != config.snapEdges else { return }
        config.snapEdges = snap
        do {
            let raw = (try? String(contentsOf: configURL, encoding: .utf8)) ?? config.serialize()
            let updated = Config.textWithSnap(raw, snap: snap)
            try updated.write(to: configURL, atomically: true, encoding: .utf8)
            lastConfigMTime = fileMTime(configURL)
            attachKqueueWatcher()
        } catch {
            notify(title: "VShot", body: "Falha ao guardar o alinhamento: \(error.localizedDescription)")
        }
    }

    private func openReadiness() {
        if let existing = activeReadiness {
            existing.present()
            return
        }
        let controller = ReadinessWindowController(
            getConfig: { [weak self] in self?.config ?? .default },
            onOpenSettings: { [weak self] in self?.openSettings() },
            onClosed: { [weak self] in self?.activeReadiness = nil }
        )
        activeReadiness = controller
        controller.present()
    }

    private func openSettings() {
        if let existing = activeSettings {
            existing.present()
            return
        }
        let controller = SettingsWindowController(
            config: config,
            baseDirectory: defaultPicturesDirectory,
            configURL: configURL,
            onApply: { [weak self] newCfg in
                guard let self = self else { return .success(()) }
                return self.applyConfigFromUI(newCfg)
            },
            onOpenRawFile: { [weak self] in
                self?.openRawConfigFile()
            },
            onRecordingChanged: { [weak self] recording in
                guard let self = self else { return }
                if recording {
                    self.hotkeys.unregisterAll()
                } else {
                    try? self.hotkeys.registerAll(config: self.config)
                }
            },
            onClosed: { [weak self] in
                self?.activeSettings = nil
            }
        )
        activeSettings = controller
        controller.present()
    }

    private func applyConfigFromUI(_ newCfg: Config) -> Result<Void, Error> {
        let oldCfg = config
        hotkeys.unregisterAll()
        do {
            try hotkeys.registerAll(config: newCfg)
        } catch {
            try? hotkeys.registerAll(config: oldCfg)
            HotKeyManager.openKeyboardShortcutsSettings()
            return .failure(error)
        }

        do {
            try newCfg.serialize().write(to: configURL, atomically: true, encoding: .utf8)
            lastConfigMTime = fileMTime(configURL)
            attachKqueueWatcher()
        } catch {
            hotkeys.unregisterAll()
            try? hotkeys.registerAll(config: oldCfg)
            return .failure(error)
        }

        config = newCfg
        tray.updateTooltip(config)
        do {
            try Autostart.apply(enabled: config.autostart)
        } catch {
            notify(title: "VShot", body: error.localizedDescription)
        }

        activeReadiness?.refreshAll()
        let conflicts = HotKeyManager.systemConflicts(for: config)
        if !conflicts.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.checkAndHandleSystemHotKeyConflicts(config: self.config)
            }
        } else {
            notify(title: "Configurações aplicadas", body: config.trayTooltip)
        }
        return .success(())
    }

    private func openRawConfigFile() {
        if !FileManager.default.fileExists(atPath: configURL.path) {
            try? config.serialize().write(to: configURL, atomically: true, encoding: .utf8)
            lastConfigMTime = fileMTime(configURL)
        }
        if NSWorkspace.shared.urlForApplication(toOpen: configURL) != nil {
            NSWorkspace.shared.open(configURL)
        } else {
            let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
            NSWorkspace.shared.open([configURL], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: Notifications

    private func setupNotifications() {
        // UNUserNotificationCenter requires a proper .app bundle identifier
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.notificationsAuthorized = granted
            }
        }
    }

    private func notify(title: String, body: String) {
        if notificationsAuthorized && Bundle.main.bundleIdentifier != nil {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req)
        } else {
            toastBanner.show(title: title, body: body)
        }
    }

    // MARK: Capture Flows

    private func prepareForFreeze(then block: @escaping () -> Void) {
        let hadPopups = textPopup.isOpen
        textPopup.close()
        toastBanner.close()
        if hadPopups {
            // Wait 1 display frame so compositor removes popup cleanly before ScreenCaptureKit grabs pixels
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: block)
        } else {
            block()
        }
    }

    func captureScreen() {
        guard !busy else { return }
        busy = true
        prepareForFreeze { [weak self] in
            guard let self = self else { return }
            CaptureEngine.freeze(allMonitors: true) { [weak self] result in
                guard let self = self else { return }
                defer { self.busy = false }
                autoreleasepool {
                    switch result {
                    case .failure(let err):
                        self.notify(title: "VShot", body: "Falha ao capturar a tela: \(err.localizedDescription)")
                    case .success(let frozen):
                        let folder = self.config.resolvedFolder(baseDirectory: self.defaultPicturesDirectory)
                        do {
                            let saved = try Storage.savePNG(frozen.compositeImage, to: folder)
                            self.notify(title: "Captura salva", body: saved.lastPathComponent)
                        } catch {
                            self.notify(title: "VShot", body: "Falha ao salvar a captura: \(error.localizedDescription)")
                        }
                    }
                }
            }
        }
    }

    func captureRegion() {
        guard !busy else { return }
        busy = true
        prepareForFreeze { [weak self] in
            guard let self = self else { return }
            CaptureEngine.freeze(allMonitors: true) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .failure(let err):
                    self.busy = false
                    self.notify(title: "VShot", body: "Falha ao capturar a tela: \(err.localizedDescription)")
                case .success(let frozen):
                    let overlay = RegionOverlayController(frozen: frozen)
                    self.activeOverlay = overlay
                    overlay.begin { [weak self] rect in
                        guard let self = self else { return }
                        self.activeOverlay = nil
                        defer { self.busy = false }
                        guard let rect = rect else { return }
                        autoreleasepool {
                            guard let cropped = frozen.crop(appKitRect: rect) else {
                                self.notify(title: "VShot", body: "Falha ao recortar a captura")
                                return
                            }
                            let folder = self.config.resolvedFolder(baseDirectory: self.defaultPicturesDirectory)
                            do {
                                let saved = try Storage.savePNG(cropped, to: folder)
                                self.notify(title: "Área salva", body: saved.lastPathComponent)
                            } catch {
                                self.notify(title: "VShot", body: "Falha ao salvar a captura: \(error.localizedDescription)")
                            }
                        }
                    }
                }
            }
        }
    }

    func captureToEditor() {
        guard !busy else { return }
        busy = true
        prepareForFreeze { [weak self] in
            guard let self = self else { return }
            CaptureEngine.freeze(allMonitors: self.config.captureAllMonitors) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .failure(let err):
                    self.busy = false
                    self.notify(title: "VShot", body: "Falha ao capturar a tela: \(err.localizedDescription)")
                case .success(let frozen):
                    let folder = self.config.resolvedFolder(baseDirectory: self.defaultPicturesDirectory)
                    let editor = EditorWindowController(
                        source: frozen.compositeImage,
                        config: self.config,
                        saveDirectory: folder,
                        onNotify: { [weak self] title, body in
                            self?.notify(title: title, body: body)
                        },
                        onClosed: { [weak self] finalSnap in
                            guard let self = self else { return }
                            self.activeEditor = nil
                            self.busy = false
                            self.persistSnapEdges(finalSnap)
                        }
                    )
                    self.activeEditor = editor
                    editor.present()
                }
            }
        }
    }

    func captureText() {
        guard !busy else { return }
        busy = true
        prepareForFreeze { [weak self] in
            guard let self = self else { return }
            CaptureEngine.freeze(allMonitors: true) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .failure(let err):
                    self.busy = false
                    self.notify(title: "VShot", body: "Falha ao capturar a tela: \(err.localizedDescription)")
                case .success(let frozen):
                    let overlay = RegionOverlayController(frozen: frozen)
                    self.activeOverlay = overlay
                    overlay.begin { [weak self] rect in
                        guard let self = self else { return }
                        self.activeOverlay = nil
                        guard let rect = rect else {
                            self.busy = false
                            return
                        }
                        guard let cropped = frozen.crop(appKitRect: rect) else {
                            self.busy = false
                            self.notify(title: "VShot", body: "Falha ao recortar a captura")
                            return
                        }

                        // Run Vision QR + OCR on background utility queue so UI stays responsive
                        DispatchQueue.global(qos: .userInitiated).async {
                            let outcome: Result<String, Error> = autoreleasepool {
                                Result { try TextRecognition.recognize(image: cropped) }
                            }
                            DispatchQueue.main.async {
                                self.busy = false
                                switch outcome {
                                case .failure(let err):
                                    self.notify(title: "VShot", body: "Falha ao reconhecer o texto: \(err.localizedDescription)")
                                case .success(let found):
                                    self.deliverRecognizedText(found)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func deliverRecognizedText(_ found: String) {
        if found.isEmpty {
            notify(title: "VShot", body: "Nenhum texto nem QR code na área escolhida")
            return
        }
        guard Clipboard.copyText(found) else {
            notify(title: "VShot", body: "Falha ao copiar para a área de transferência")
            return
        }
        if found.contains("\n") {
            textPopup.show(text: found) { [weak self] joined in
                if !Clipboard.copyText(joined) {
                    self?.notify(title: "VShot", body: "Falha ao copiar para a área de transferência")
                }
            }
        } else {
            notify(title: "Texto copiado", body: TextRecognition.shortened(found))
        }
    }
}
