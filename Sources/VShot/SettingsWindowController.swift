import Foundation
import AppKit
import VShotCore

// MARK: - Native AppKit Settings Window (Lazy, Zero Idle RAM When Closed)

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private var draft: Config
    private let baseDirectory: URL
    private let configURL: URL

    private let onApply: (Config) -> Result<Void, Error>
    private let onOpenRawFile: () -> Void
    private let onRecordingChanged: (Bool) -> Void
    private let onClosed: () -> Void

    private var activeRecorder: ShortcutRecorderButton?
    private var didClose = false

    // General tab controls
    private let folderField = NSTextField()
    private let allMonitorsCheck = NSButton(checkboxWithTitle: "Capturar todos os monitores ao abrir o editor", target: nil, action: nil)
    private let autostartCheck = NSButton(checkboxWithTitle: "Iniciar automaticamente com o macOS", target: nil, action: nil)
    private let snapEdgesCheck = NSButton(checkboxWithTitle: "Alinhar marcações às bordas (guias e encaixe)", target: nil, action: nil)
    private let zoomPopup = NSPopUpButton()

    // Shortcuts tab controls
    private var captureRecorders: [(key: WritableKeyPath<Config, KeyCombo>, label: String, button: ShortcutRecorderButton)] = []
    private var editorRecorders: [(key: WritableKeyPath<Config, KeyCombo>, label: String, button: ShortcutRecorderButton)] = []
    private let conflictBanner = NSView()
    private let conflictLabel = NSTextField(wrappingLabelWithString: "")
    private let openMacShortcutsBtn = NSButton(title: "Abrir Atalhos do macOS", target: nil, action: nil)

    // Tools tab controls
    private var toolRecorders: [(tool: Tool, button: ShortcutRecorderButton)] = []

    // Footer status
    private let errorLabel = NSTextField(labelWithString: "")

    init(
        config: Config,
        baseDirectory: URL,
        configURL: URL,
        onApply: @escaping (Config) -> Result<Void, Error>,
        onOpenRawFile: @escaping () -> Void,
        onRecordingChanged: @escaping (Bool) -> Void,
        onClosed: @escaping () -> Void
    ) {
        self.draft = config
        self.baseDirectory = baseDirectory
        self.configURL = configURL
        self.onApply = onApply
        self.onOpenRawFile = onOpenRawFile
        self.onRecordingChanged = onRecordingChanged
        self.onClosed = onClosed

        let width: CGFloat = 580
        let height: CGFloat = 460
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
        window.title = "Configurações do VShot"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        window.delegate = self

        buildUI(in: window)
        populateFields()
        refreshConflictBanner()
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - UI Construction

    private func buildUI(in window: NSWindow) {
        let root = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = root

        let tabView = NSTabView()
        tabView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(tabView)

        let generalTab = NSTabViewItem(identifier: "general")
        generalTab.label = "Geral"
        generalTab.view = buildGeneralTab()
        tabView.addTabViewItem(generalTab)

        let shortcutsTab = NSTabViewItem(identifier: "shortcuts")
        shortcutsTab.label = "Atalhos"
        shortcutsTab.view = buildShortcutsTab()
        tabView.addTabViewItem(shortcutsTab)

        let toolsTab = NSTabViewItem(identifier: "tools")
        toolsTab.label = "Ferramentas"
        toolsTab.view = buildToolsTab()
        tabView.addTabViewItem(toolsTab)

        // Error label above footer
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.textColor = .systemRed
        errorLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        errorLabel.lineBreakMode = .byTruncatingTail
        errorLabel.stringValue = ""
        root.addSubview(errorLabel)

        // Footer buttons
        let restoreBtn = NSButton(title: "Restaurar padrão", target: self, action: #selector(restoreDefaults))
        restoreBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(restoreBtn)

        let openFileBtn = NSButton(title: "Editar vshot.conf…", target: self, action: #selector(openRawConfig))
        openFileBtn.toolTip = configURL.path
        openFileBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(openFileBtn)

        let cancelBtn = NSButton(title: "Cancelar", target: self, action: #selector(cancelClicked))
        cancelBtn.keyEquivalent = "\u{1b}"
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(cancelBtn)

        let saveBtn = NSButton(title: "Salvar", target: self, action: #selector(saveClicked))
        saveBtn.keyEquivalent = "\r"
        saveBtn.bezelStyle = .rounded
        saveBtn.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(saveBtn)

        NSLayoutConstraint.activate([
            tabView.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            tabView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            tabView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            tabView.bottomAnchor.constraint(equalTo: errorLabel.topAnchor, constant: -8),

            errorLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            errorLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            errorLabel.bottomAnchor.constraint(equalTo: saveBtn.topAnchor, constant: -10),
            errorLabel.heightAnchor.constraint(equalToConstant: 16),

            restoreBtn.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            restoreBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            openFileBtn.leadingAnchor.constraint(equalTo: restoreBtn.trailingAnchor, constant: 8),
            openFileBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),

            saveBtn.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            saveBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            saveBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 84),

            cancelBtn.trailingAnchor.constraint(equalTo: saveBtn.leadingAnchor, constant: -8),
            cancelBtn.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            cancelBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 84)
        ])
    }

    private func buildGeneralTab() -> NSView {
        let container = NSView()

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        // Folder row
        let folderTitle = makeSectionLabel("Pasta das capturas")
        stack.addArrangedSubview(folderTitle)

        let folderRow = NSStackView()
        folderRow.orientation = .horizontal
        folderRow.spacing = 8
        folderRow.alignment = .centerY
        folderRow.translatesAutoresizingMaskIntoConstraints = false

        folderField.placeholderString = "~/Pictures/VShot"
        folderField.translatesAutoresizingMaskIntoConstraints = false
        folderField.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true

        let chooseBtn = NSButton(title: "Escolher…", target: self, action: #selector(chooseFolder))
        let revealBtn = NSButton(title: "Abrir", target: self, action: #selector(revealFolder))
        folderRow.addArrangedSubview(folderField)
        folderRow.addArrangedSubview(chooseBtn)
        folderRow.addArrangedSubview(revealBtn)
        stack.addArrangedSubview(folderRow)

        let folderHint = NSTextField(labelWithString: "Caminho completo (ex.: ~/Pictures/VShot) ou um nome de pasta dentro de Imagens. Configuração salva em ~/Library/Application Support/VShot/vshot.conf.")
        folderHint.font = NSFont.systemFont(ofSize: 11)
        folderHint.textColor = .secondaryLabelColor
        folderHint.maximumNumberOfLines = 2
        folderHint.lineBreakMode = .byWordWrapping
        folderHint.preferredMaxLayoutWidth = 510
        stack.addArrangedSubview(folderHint)

        // Zoom wheel mode row
        let zoomRow = NSStackView()
        zoomRow.orientation = .horizontal
        zoomRow.spacing = 10
        zoomRow.alignment = .centerY
        let zoomLabel = NSTextField(labelWithString: "Zoom no editor com a roda do mouse:")
        zoomPopup.removeAllItems()
        for mode in WheelMode.allCases {
            zoomPopup.addItem(withTitle: mode.displayName)
            zoomPopup.lastItem?.representedObject = mode
        }
        zoomRow.addArrangedSubview(zoomLabel)
        zoomRow.addArrangedSubview(zoomPopup)
        stack.addArrangedSubview(zoomRow)

        let zoomHint = NSTextField(labelWithString: "As outras combinações da roda ajustam o tamanho da ferramenta selecionada.")
        zoomHint.font = NSFont.systemFont(ofSize: 11)
        zoomHint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(zoomHint)

        // Checkboxes
        let behaviorTitle = makeSectionLabel("Comportamento")
        stack.addArrangedSubview(behaviorTitle)
        stack.addArrangedSubview(autostartCheck)
        stack.addArrangedSubview(allMonitorsCheck)
        stack.addArrangedSubview(snapEdgesCheck)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18)
        ])

        return container
    }

    private func buildShortcutsTab() -> NSView {
        let container = NSView()

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        let tip = NSTextField(labelWithString: "Clique em um atalho e pressione a nova combinação. Pressione Esc para cancelar a gravação.")
        tip.font = NSFont.systemFont(ofSize: 11.5)
        tip.textColor = .secondaryLabelColor
        stack.addArrangedSubview(tip)

        // Two-column layout: Global Capture shortcuts | Editor Action shortcuts
        let columns = NSStackView()
        columns.orientation = .horizontal
        columns.alignment = .top
        columns.distribution = .fillEqually
        columns.spacing = 24
        columns.translatesAutoresizingMaskIntoConstraints = false

        let leftCol = NSStackView()
        leftCol.orientation = .vertical
        leftCol.alignment = .leading
        leftCol.spacing = 8
        leftCol.addArrangedSubview(makeSectionLabel("Captura global"))

        let captureItems: [(WritableKeyPath<Config, KeyCombo>, String)] = [
            (\.captureScreen, "Capturar tela"),
            (\.captureRegion, "Capturar área"),
            (\.captureEditor, "Capturar e editar"),
            (\.captureText,   "Capturar texto / QR")
        ]
        for (kp, title) in captureItems {
            let rec = makeRecorder(mode: .globalCombo) { [weak self] combo in
                self?.draft[keyPath: kp] = combo
                self?.errorLabel.stringValue = ""
                self?.refreshConflictBanner()
            }
            captureRecorders.append((kp, title, rec))
            leftCol.addArrangedSubview(makeShortcutRow(label: title, recorder: rec))
        }

        let rightCol = NSStackView()
        rightCol.orientation = .vertical
        rightCol.alignment = .leading
        rightCol.spacing = 8
        rightCol.addArrangedSubview(makeSectionLabel("Ações do editor"))

        let editorItems: [(WritableKeyPath<Config, KeyCombo>, String)] = [
            (\.copy, "Copiar"),
            (\.save, "Salvar"),
            (\.undo, "Desfazer"),
            (\.redo, "Refazer")
        ]
        for (kp, title) in editorItems {
            let rec = makeRecorder(mode: .editorCombo) { [weak self] combo in
                self?.draft[keyPath: kp] = combo
                self?.errorLabel.stringValue = ""
            }
            editorRecorders.append((kp, title, rec))
            rightCol.addArrangedSubview(makeShortcutRow(label: title, recorder: rec))
        }

        columns.addArrangedSubview(leftCol)
        columns.addArrangedSubview(rightCol)
        stack.addArrangedSubview(columns)

        // Live macOS system conflict status banner (clean layer-backed container, zero NSBox titlebar clipping)
        conflictBanner.wantsLayer = true
        conflictBanner.layer?.cornerRadius = 8
        conflictBanner.layer?.borderWidth = 1
        conflictBanner.translatesAutoresizingMaskIntoConstraints = false

        conflictLabel.font = NSFont.systemFont(ofSize: 12)
        conflictLabel.textColor = .labelColor
        conflictLabel.lineBreakMode = .byWordWrapping
        conflictLabel.maximumNumberOfLines = 3
        conflictLabel.translatesAutoresizingMaskIntoConstraints = false
        conflictLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        conflictLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        openMacShortcutsBtn.target = self
        openMacShortcutsBtn.action = #selector(openSystemShortcuts)
        openMacShortcutsBtn.controlSize = .small
        openMacShortcutsBtn.bezelStyle = .rounded
        openMacShortcutsBtn.translatesAutoresizingMaskIntoConstraints = false
        openMacShortcutsBtn.setContentHuggingPriority(.required, for: .horizontal)
        openMacShortcutsBtn.setContentCompressionResistancePriority(.required, for: .horizontal)

        conflictBanner.addSubview(conflictLabel)
        conflictBanner.addSubview(openMacShortcutsBtn)
        NSLayoutConstraint.activate([
            conflictLabel.leadingAnchor.constraint(equalTo: conflictBanner.leadingAnchor, constant: 12),
            conflictLabel.topAnchor.constraint(equalTo: conflictBanner.topAnchor, constant: 10),
            conflictLabel.bottomAnchor.constraint(equalTo: conflictBanner.bottomAnchor, constant: -10),
            conflictLabel.trailingAnchor.constraint(lessThanOrEqualTo: openMacShortcutsBtn.leadingAnchor, constant: -12),

            openMacShortcutsBtn.trailingAnchor.constraint(equalTo: conflictBanner.trailingAnchor, constant: -12),
            openMacShortcutsBtn.centerYAnchor.constraint(equalTo: conflictBanner.centerYAnchor),
            conflictBanner.heightAnchor.constraint(greaterThanOrEqualToConstant: 42)
        ])
        stack.addArrangedSubview(conflictBanner)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            columns.widthAnchor.constraint(equalTo: stack.widthAnchor),
            conflictBanner.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        return container
    }

    private func buildToolsTab() -> NSView {
        let container = NSView()

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        let tip = NSTextField(labelWithString: "Tecla única (sem modificador) para escolher cada ferramenta no editor. As teclas 1, 2 e F10 são reservadas.")
        tip.font = NSFont.systemFont(ofSize: 11.5)
        tip.textColor = .secondaryLabelColor
        stack.addArrangedSubview(tip)

        let columns = NSStackView()
        columns.orientation = .horizontal
        columns.alignment = .top
        columns.distribution = .fillEqually
        columns.spacing = 24
        columns.translatesAutoresizingMaskIntoConstraints = false

        let leftCol = NSStackView()
        leftCol.orientation = .vertical
        leftCol.alignment = .leading
        leftCol.spacing = 6

        let rightCol = NSStackView()
        rightCol.orientation = .vertical
        rightCol.alignment = .leading
        rightCol.spacing = 6

        let tools = Tool.allCases
        let split = (tools.count + 1) / 2 // 7 left, 6 right
        for (idx, tool) in tools.enumerated() {
            let shortName: String = (tool == .select) ? "Selecionar / Recortar" : tool.label
            let rec = makeRecorder(mode: .toolKey) { [weak self] combo in
                self?.draft.toolKeys[tool] = combo.keyCode
                self?.errorLabel.stringValue = ""
            }
            toolRecorders.append((tool, rec))
            let row = makeShortcutRow(label: shortName, recorder: rec, labelWidth: 145, buttonWidth: 74)
            if idx < split {
                leftCol.addArrangedSubview(row)
            } else {
                rightCol.addArrangedSubview(row)
            }
        }

        columns.addArrangedSubview(leftCol)
        columns.addArrangedSubview(rightCol)
        stack.addArrangedSubview(columns)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            columns.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])

        return container
    }

    private func makeSectionLabel(_ text: String) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        return lbl
    }

    private func makeShortcutRow(label: String, recorder: ShortcutRecorderButton, labelWidth: CGFloat = 128, buttonWidth: CGFloat = 122) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        let lbl = NSTextField(labelWithString: label)
        lbl.font = NSFont.systemFont(ofSize: 12.5)
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.widthAnchor.constraint(equalToConstant: labelWidth).isActive = true

        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.widthAnchor.constraint(equalToConstant: buttonWidth).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 24).isActive = true

        row.addArrangedSubview(lbl)
        row.addArrangedSubview(recorder)
        return row
    }

    private func makeRecorder(mode: ShortcutRecorderMode, onRecorded: @escaping (KeyCombo) -> Void) -> ShortcutRecorderButton {
        let btn = ShortcutRecorderButton(mode: mode)
        btn.onBeginRecording = { [weak self, weak btn] in
            guard let self = self, let btn = btn else { return }
            if let prev = self.activeRecorder, prev !== btn {
                prev.stopRecording()
            }
            self.activeRecorder = btn
            self.onRecordingChanged(true)
        }
        btn.onEndRecording = { [weak self, weak btn] in
            guard let self = self else { return }
            if self.activeRecorder === btn {
                self.activeRecorder = nil
                self.onRecordingChanged(false)
            }
        }
        btn.onValidationError = { [weak self] msg in
            self?.errorLabel.stringValue = msg
        }
        btn.onRecorded = onRecorded
        return btn
    }

    // MARK: - Populate & Conflict Check

    private func populateFields() {
        folderField.stringValue = draft.folder
        allMonitorsCheck.state = draft.captureAllMonitors ? .on : .off
        autostartCheck.state = draft.autostart ? .on : .off
        snapEdgesCheck.state = draft.snapEdges ? .on : .off

        if let idx = WheelMode.allCases.firstIndex(of: draft.zoom) {
            zoomPopup.selectItem(at: idx)
        }

        for item in captureRecorders {
            item.button.combo = draft[keyPath: item.key]
        }
        for item in editorRecorders {
            item.button.combo = draft[keyPath: item.key]
        }
        for item in toolRecorders {
            item.button.combo = KeyCombo(modifiers: [], keyCode: draft.keyCode(for: item.tool))
        }
        errorLabel.stringValue = ""
    }

    private func refreshConflictBanner() {
        let conflicts = HotKeyManager.systemConflicts(for: draft)
        conflictBanner.isHidden = false
        if conflicts.isEmpty {
            conflictBanner.layer?.borderColor = NSColor.systemGreen.withAlphaComponent(0.55).cgColor
            conflictBanner.layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.12).cgColor
            conflictLabel.stringValue = "✓ Nenhum conflito detectado com os atalhos ativos do macOS."
            openMacShortcutsBtn.isHidden = false
            openMacShortcutsBtn.title = "Atalhos do macOS…"
        } else {
            conflictBanner.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.75).cgColor
            conflictBanner.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.16).cgColor
            let names = conflicts.map { c -> String in
                if let desc = c.systemDescription {
                    return "\(c.actionName) (\(c.combo.displayString) — \(desc))"
                }
                return "\(c.actionName) (\(c.combo.displayString))"
            }.joined(separator: "; ")
            conflictLabel.stringValue = "⚠ Conflito com o macOS: \(names)."
            openMacShortcutsBtn.isHidden = false
            openMacShortcutsBtn.title = "Abrir Atalhos do macOS"
        }
    }

    // MARK: - Actions

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Escolher pasta"
        panel.directoryURL = draft.resolvedFolder(baseDirectory: baseDirectory)
        guard let win = window else { return }
        panel.beginSheetModal(for: win) { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self = self else { return }
            self.folderField.stringValue = url.path
            self.draft.folder = url.path
        }
    }

    @objc private func revealFolder() {
        var temp = draft
        let trimmed = folderField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { temp.folder = trimmed }
        let dir = temp.resolvedFolder(baseDirectory: baseDirectory)
        try? Storage.ensureDir(dir)
        NSWorkspace.shared.open(dir)
    }

    @objc private func openSystemShortcuts() {
        HotKeyManager.openKeyboardShortcutsSettings()
    }

    @objc private func openRawConfig() {
        stopAnyRecorder()
        onOpenRawFile()
    }

    @objc private func restoreDefaults() {
        stopAnyRecorder()
        draft = .default
        populateFields()
        refreshConflictBanner()
    }

    @objc private func cancelClicked() {
        stopAnyRecorder()
        window?.close()
    }

    @objc private func saveClicked() {
        stopAnyRecorder()

        draft.folder = folderField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.captureAllMonitors = (allMonitorsCheck.state == .on)
        draft.autostart = (autostartCheck.state == .on)
        draft.snapEdges = (snapEdgesCheck.state == .on)
        if let selected = zoomPopup.selectedItem?.representedObject as? WheelMode {
            draft.zoom = selected
        }

        do {
            try Config.validate(draft)
        } catch {
            errorLabel.stringValue = error.localizedDescription
            NSSound.beep()
            return
        }

        switch onApply(draft) {
        case .success:
            window?.close()
        case .failure(let err):
            errorLabel.stringValue = err.localizedDescription
            NSSound.beep()
        }
    }

    private func stopAnyRecorder() {
        if let rec = activeRecorder {
            rec.stopRecording()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshConflictBanner()
    }

    func windowWillClose(_ notification: Notification) {
        guard !didClose else { return }
        didClose = true
        stopAnyRecorder()
        onClosed()
    }
}

// MARK: - Interactive Shortcut Recorder Control

private enum ShortcutRecorderMode {
    case globalCombo
    case editorCombo
    case toolKey
}

private final class ShortcutRecorderButton: NSButton {
    let mode: ShortcutRecorderMode
    var combo: KeyCombo = KeyCombo(modifiers: [], keyCode: KeyCodeMap.keyA) {
        didSet { updateTitle() }
    }

    var onBeginRecording: (() -> Void)?
    var onEndRecording: (() -> Void)?
    var onRecorded: ((KeyCombo) -> Void)?
    var onValidationError: ((String) -> Void)?

    private var recording = false
    private var localMonitor: Any?

    init(mode: ShortcutRecorderMode) {
        self.mode = mode
        super.init(frame: .zero)
        bezelStyle = .rounded
        font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        target = self
        action = #selector(toggleRecording)
        updateTitle()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        removeMonitor()
    }

    private func updateTitle() {
        if recording {
            title = "Pressione…"
            contentTintColor = .controlAccentColor
        } else {
            title = combo.displayString
            contentTintColor = nil
        }
    }

    @objc private func toggleRecording() {
        if recording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        guard !recording else { return }
        recording = true
        updateTitle()
        onBeginRecording?()

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.recording else { return event }
            return self.handleKeyEvent(event) ? nil : event
        }
    }

    func stopRecording() {
        guard recording else { return }
        recording = false
        removeMonitor()
        updateTitle()
        onEndRecording?()
    }

    private func removeMonitor() {
        if let m = localMonitor {
            NSEvent.removeMonitor(m)
            localMonitor = nil
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        let code = UInt32(event.keyCode)
        if code == KeyCodeMap.keyEscape {
            stopRecording()
            return true
        }

        var mods: KeyModifiers = []
        if event.modifierFlags.contains(.control) { mods.insert(.ctrl) }
        if event.modifierFlags.contains(.shift)   { mods.insert(.shift) }
        if event.modifierFlags.contains(.option)  { mods.insert(.alt) }
        if event.modifierFlags.contains(.command) { mods.insert(.cmd) }

        let keyName = KeyCodeMap.name(for: code)
        guard keyName != "?" else {
            onValidationError?("Tecla não suportada como atalho.")
            NSSound.beep()
            return true
        }

        switch mode {
        case .globalCombo:
            let newCombo = KeyCombo(modifiers: mods, keyCode: code)
            combo = newCombo
            stopRecording()
            onRecorded?(newCombo)
        case .editorCombo:
            if mods.intersection([.cmd, .ctrl, .alt]).isEmpty {
                onValidationError?("O atalho do editor precisa incluir Cmd, Ctrl ou Alt.")
                NSSound.beep()
                return true
            }
            let newCombo = KeyCombo(modifiers: mods, keyCode: code)
            combo = newCombo
            stopRecording()
            onRecorded?(newCombo)
        case .toolKey:
            if !mods.isEmpty {
                onValidationError?("A tecla de ferramenta não aceita modificador.")
                NSSound.beep()
                return true
            }
            if !Config.isAllowedToolKey(code) {
                onValidationError?("A tecla \(keyName) é reservada e não serve para ferramenta.")
                NSSound.beep()
                return true
            }
            let newCombo = KeyCombo(modifiers: [], keyCode: code)
            combo = newCombo
            stopRecording()
            onRecorded?(newCombo)
        }
        return true
    }
}
