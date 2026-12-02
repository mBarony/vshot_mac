import Foundation

// MARK: - Key Modifiers & Key Codes (macOS virtual key codes)

public struct KeyModifiers: OptionSet, Equatable, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let ctrl  = KeyModifiers(rawValue: 1 << 0)
    public static let shift = KeyModifiers(rawValue: 1 << 1)
    public static let alt   = KeyModifiers(rawValue: 1 << 2)
    public static let cmd   = KeyModifiers(rawValue: 1 << 3)
}

public struct KeyCombo: Equatable, Hashable, Sendable {
    public var modifiers: KeyModifiers
    public var keyCode: UInt32

    public init(modifiers: KeyModifiers = [], keyCode: UInt32) {
        self.modifiers = modifiers
        self.keyCode = keyCode
    }

    public var displayString: String {
        var parts: [String] = []
        if modifiers.contains(.cmd)   { parts.append("Cmd") }
        if modifiers.contains(.ctrl)  { parts.append("Ctrl") }
        if modifiers.contains(.alt)   { parts.append("Alt") }
        if modifiers.contains(.shift) { parts.append("Shift") }
        parts.append(KeyCodeMap.name(for: keyCode))
        return parts.joined(separator: "+")
    }
}

/// Maps logical key names to macOS Carbon virtual key codes (ANSI layout).
public enum KeyCodeMap {
    // Letters A-Z (Carbon ANSI kVK_ANSI_*)
    public static let keyA: UInt32 = 0x00
    public static let keyS: UInt32 = 0x01
    public static let keyD: UInt32 = 0x02
    public static let keyF: UInt32 = 0x03
    public static let keyH: UInt32 = 0x04
    public static let keyG: UInt32 = 0x05
    public static let keyZ: UInt32 = 0x06
    public static let keyX: UInt32 = 0x07
    public static let keyC: UInt32 = 0x08
    public static let keyV: UInt32 = 0x09
    public static let keyB: UInt32 = 0x0B
    public static let keyQ: UInt32 = 0x0C
    public static let keyW: UInt32 = 0x0D
    public static let keyE: UInt32 = 0x0E
    public static let keyR: UInt32 = 0x0F
    public static let keyY: UInt32 = 0x10
    public static let keyT: UInt32 = 0x11
    public static let key1: UInt32 = 0x12
    public static let key2: UInt32 = 0x13
    public static let key3: UInt32 = 0x14
    public static let key4: UInt32 = 0x15
    public static let key6: UInt32 = 0x16
    public static let key5: UInt32 = 0x17
    public static let keyEqual: UInt32 = 0x18
    public static let key9: UInt32 = 0x19
    public static let key7: UInt32 = 0x1A
    public static let keyMinus: UInt32 = 0x1B
    public static let key8: UInt32 = 0x1C
    public static let key0: UInt32 = 0x1D
    public static let keyO: UInt32 = 0x1F
    public static let keyU: UInt32 = 0x20
    public static let keyI: UInt32 = 0x22
    public static let keyP: UInt32 = 0x23
    public static let keyReturn: UInt32 = 0x24
    public static let keyL: UInt32 = 0x25
    public static let keyJ: UInt32 = 0x26
    public static let keyK: UInt32 = 0x28
    public static let keyN: UInt32 = 0x2D
    public static let keyM: UInt32 = 0x2E
    public static let keyTab: UInt32 = 0x30
    public static let keySpace: UInt32 = 0x31
    public static let keyGrave: UInt32 = 0x32
    public static let keyDelete: UInt32 = 0x33
    public static let keyEscape: UInt32 = 0x35
    public static let keyComma: UInt32 = 0x2B
    public static let keySlash: UInt32 = 0x2C
    public static let keyPeriod: UInt32 = 0x2F
    public static let keyForwardDelete: UInt32 = 0x75
    public static let keyLeftArrow: UInt32 = 0x7B
    public static let keyRightArrow: UInt32 = 0x7C
    public static let keyDownArrow: UInt32 = 0x7D
    public static let keyUpArrow: UInt32 = 0x7E
    public static let keyKeypadPlus: UInt32 = 0x45
    public static let keyKeypadMinus: UInt32 = 0x4E
    public static let keyKeypad0: UInt32 = 0x52
    public static let keyKeypad1: UInt32 = 0x53
    public static let keyKeypad2: UInt32 = 0x54

    // Function keys F1-F20
    public static let keyF1: UInt32 = 0x7A
    public static let keyF2: UInt32 = 0x78
    public static let keyF3: UInt32 = 0x63
    public static let keyF4: UInt32 = 0x76
    public static let keyF5: UInt32 = 0x60
    public static let keyF6: UInt32 = 0x61
    public static let keyF7: UInt32 = 0x62
    public static let keyF8: UInt32 = 0x64
    public static let keyF9: UInt32 = 0x65
    public static let keyF10: UInt32 = 0x6D
    public static let keyF11: UInt32 = 0x67
    public static let keyF12: UInt32 = 0x6F
    public static let keyF13: UInt32 = 0x69
    public static let keyF14: UInt32 = 0x6B
    public static let keyF15: UInt32 = 0x71
    public static let keyF16: UInt32 = 0x6A
    public static let keyF17: UInt32 = 0x40
    public static let keyF18: UInt32 = 0x4F
    public static let keyF19: UInt32 = 0x50
    public static let keyF20: UInt32 = 0x5A

    private static let nameToCode: [String: UInt32] = [
        "A": keyA, "B": keyB, "C": keyC, "D": keyD, "E": keyE, "F": keyF,
        "G": keyG, "H": keyH, "I": keyI, "J": keyJ, "K": keyK, "L": keyL,
        "M": keyM, "N": keyN, "O": keyO, "P": keyP, "Q": keyQ, "R": keyR,
        "S": keyS, "T": keyT, "U": keyU, "V": keyV, "W": keyW, "X": keyX,
        "Y": keyY, "Z": keyZ,
        "0": key0, "1": key1, "2": key2, "3": key3, "4": key4,
        "5": key5, "6": key6, "7": key7, "8": key8, "9": key9,
        "F1": keyF1, "F2": keyF2, "F3": keyF3, "F4": keyF4, "F5": keyF5,
        "F6": keyF6, "F7": keyF7, "F8": keyF8, "F9": keyF9, "F10": keyF10,
        "F11": keyF11, "F12": keyF12, "F13": keyF13, "F14": keyF14, "F15": keyF15,
        "F16": keyF16, "F17": keyF17, "F18": keyF18, "F19": keyF19, "F20": keyF20,
        "PRINTSCREEN": keyF13, "PRTSC": keyF13,
        "PAUSE": keyF15,
        "INSERT": 0x72
    ]

    private static let codeToName: [UInt32: String] = {
        var map: [UInt32: String] = [:]
        for (name, code) in nameToCode {
            if name == "PRINTSCREEN" || name == "PRTSC" || name == "PAUSE" { continue }
            map[code] = name
        }
        map[0x72] = "Insert"
        return map
    }()

    public static func code(for rawName: String) -> UInt32? {
        let up = rawName.trimmingCharacters(in: .whitespaces).uppercased()
        if up.hasPrefix("F"), up.count >= 2 {
            let digits = String(up.dropFirst())
            if digits.hasPrefix("0") { return nil } // reject F01, F0
        }
        return nameToCode[up]
    }

    public static func name(for code: UInt32) -> String {
        codeToName[code] ?? "?"
    }
}

// MARK: - Config Model

public struct ConfigError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct Config: Equatable, Sendable {
    public var captureScreen: KeyCombo
    public var captureRegion: KeyCombo
    public var captureEditor: KeyCombo
    public var captureText: KeyCombo
    public var captureAllMonitors: Bool

    public var copy: KeyCombo
    public var save: KeyCombo
    public var undo: KeyCombo
    public var redo: KeyCombo

    public var toolKeys: [Tool: UInt32]
    public var zoom: WheelMode
    public var folder: String
    public var autostart: Bool
    public var snapEdges: Bool

    public init(
        captureScreen: KeyCombo = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key1),
        captureRegion: KeyCombo = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key2),
        captureEditor: KeyCombo = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key3),
        captureText: KeyCombo = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key4),
        captureAllMonitors: Bool = false,
        copy: KeyCombo = KeyCombo(modifiers: [.cmd], keyCode: KeyCodeMap.keyC),
        save: KeyCombo = KeyCombo(modifiers: [.cmd], keyCode: KeyCodeMap.keyS),
        undo: KeyCombo = KeyCombo(modifiers: [.cmd], keyCode: KeyCodeMap.keyZ),
        redo: KeyCombo = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.keyZ),
        toolKeys: [Tool: UInt32] = Config.defaultToolKeys(),
        zoom: WheelMode = .plain,
        folder: String = "~/Pictures/VShot",
        autostart: Bool = true,
        snapEdges: Bool = true
    ) {
        self.captureScreen = captureScreen
        self.captureRegion = captureRegion
        self.captureEditor = captureEditor
        self.captureText = captureText
        self.captureAllMonitors = captureAllMonitors
        self.copy = copy
        self.save = save
        self.undo = undo
        self.redo = redo
        self.toolKeys = toolKeys
        self.zoom = zoom
        self.folder = folder
        self.autostart = autostart
        self.snapEdges = snapEdges
    }

    public static func defaultToolKeys() -> [Tool: UInt32] {
        var dict: [Tool: UInt32] = [:]
        for tool in Tool.allCases {
            dict[tool] = KeyCodeMap.code(for: tool.defaultKeyName)!
        }
        return dict
    }

    public static var `default`: Config { Config() }

    public func keyCode(for tool: Tool) -> UInt32 {
        toolKeys[tool] ?? KeyCodeMap.code(for: tool.defaultKeyName)!
    }

    public func keyName(for tool: Tool) -> String {
        KeyCodeMap.name(for: keyCode(for: tool))
    }

    public func tool(forKeyCode code: UInt32) -> Tool? {
        for tool in Tool.allCases {
            if keyCode(for: tool) == code { return tool }
        }
        return nil
    }

    public var trayTooltip: String {
        "VShot — \(captureScreen.displayString) tela, \(captureRegion.displayString) área, \(captureEditor.displayString) editor, \(captureText.displayString) texto"
    }

    public func resolvedFolder(baseDirectory: URL) -> URL {
        let expanded = (folder as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
        return baseDirectory.appendingPathComponent(expanded, isDirectory: true)
    }

    public static var standardConfigDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("VShot", isDirectory: true)
    }

    public static var standardPicturesDirectory: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true)
    }

    // MARK: - Conf Serialization

    public func serialize() -> String {
        var lines: [String] = []
        lines.append("# VShot — configurações. Salve o arquivo e a aplicação o relê sozinha.")
        lines.append("# Um erro numa linha aparece na notificação, e as configurações anteriores")
        lines.append("# continuam valendo até ele ser corrigido.")
        lines.append("")
        lines.append("# Atalhos globais de captura: Ctrl, Shift, Alt (Option) e Cmd, mais uma tecla — uma letra,")
        lines.append("# um algarismo ou F1 a F20. Evite Cmd+Shift+3/4/5 se usar os atalhos nativos do macOS.")
        lines.append("captura_tela = \(captureScreen.displayString)")
        lines.append("captura_area = \(captureRegion.displayString)")
        lines.append("captura_editor = \(captureEditor.displayString)")
        lines.append("captura_texto = \(captureText.displayString)")
        lines.append("")
        lines.append("# Capturar todos os monitores na captura para o editor: sim, ou nao para só o monitor em que está o ponteiro.")
        lines.append("capturar_todos_monitores = \(captureAllMonitors ? "sim" : "nao")")
        lines.append("")
        lines.append("# Ações do editor: Cmd, Ctrl ou Alt, com ou sem Shift, mais uma tecla.")
        lines.append("copiar = \(copy.displayString)")
        lines.append("salvar = \(save.displayString)")
        lines.append("desfazer = \(undo.displayString)")
        lines.append("refazer = \(redo.displayString)")
        lines.append("")
        lines.append("# A tecla que escolhe cada ferramenta no editor, sem modificador.")
        for tool in Tool.allCases {
            lines.append("\(tool.configKey) = \(keyName(for: tool))")
        }
        lines.append("")
        lines.append("# Qual roda aproxima e afasta: roda, ctrl+roda ou shift+roda. As outras duas")
        lines.append("# mudam o tamanho da ferramenta.")
        lines.append("zoom = \(zoom.rawValue)")
        lines.append("")
        lines.append("# A pasta das capturas: um caminho completo (ex.: ~/Pictures/VShot) ou um nome dentro de Imagens.")
        lines.append("pasta = \(folder)")
        lines.append("")
        lines.append("# Abrir a aplicação junto com o macOS: sim ou nao.")
        lines.append("iniciar_com_macos = \(autostart ? "sim" : "nao")")
        lines.append("")
        lines.append("# Alinhar as marcações umas às outras ao mover, redimensionar e criar: sim ou nao. O botão da barra do editor muda esta linha.")
        lines.append("alinhar_bordas = \(snapEdges ? "sim" : "nao")")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func stripComment(_ line: String) -> String {
        var cut = line.endIndex
        if let hash = line.firstIndex(of: "#"), hash < cut { cut = hash }
        if let semi = line.firstIndex(of: ";"), semi < cut { cut = semi }
        return String(line[..<cut])
    }

    // MARK: - Conf Parsing

    public static func parse(_ rawText: String) throws -> Config {
        var text = rawText
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }

        var cfg = Config.default
        let rawLines = text.components(separatedBy: .newlines)

        for (idx, rawLine) in rawLines.enumerated() {
            let lineNum = idx + 1
            let noComment = stripComment(rawLine)
            let trimmed = noComment.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            guard let eq = trimmed.firstIndex(of: "=") else {
                throw ConfigError("linha \(lineNum): falta o \"=\"")
            }

            let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)

            switch key {
            case "captura_tela":
                cfg.captureScreen = try parseCombo(value, line: lineNum, requireModifier: false)
            case "captura_area":
                cfg.captureRegion = try parseCombo(value, line: lineNum, requireModifier: false)
            case "captura_editor":
                cfg.captureEditor = try parseCombo(value, line: lineNum, requireModifier: false)
            case "captura_texto":
                cfg.captureText = try parseCombo(value, line: lineNum, requireModifier: false)
            case "capturar_todos_monitores":
                cfg.captureAllMonitors = try parseYes(value, line: lineNum)
            case "copiar":
                cfg.copy = try parseEditorCombo(value, line: lineNum)
            case "salvar":
                cfg.save = try parseEditorCombo(value, line: lineNum)
            case "desfazer":
                cfg.undo = try parseEditorCombo(value, line: lineNum)
            case "refazer":
                cfg.redo = try parseEditorCombo(value, line: lineNum)
            case "zoom":
                cfg.zoom = try parseWheel(value, line: lineNum)
            case "pasta":
                if value.isEmpty {
                    throw ConfigError("linha \(lineNum): a pasta não pode ficar vazia")
                }
                cfg.folder = value
            case "iniciar_com_macos", "iniciar_com_windows":
                cfg.autostart = try parseYes(value, line: lineNum)
            case "alinhar_bordas":
                cfg.snapEdges = try parseYes(value, line: lineNum)
            default:
                if let tool = Tool.allCases.first(where: { $0.configKey == key }) {
                    cfg.toolKeys[tool] = try parseToolKey(value, line: lineNum)
                } else {
                    throw ConfigError("linha \(lineNum): opção desconhecida \"\(key)\"")
                }
            }
        }

        try validate(cfg)
        return cfg
    }

    public static func validate(_ cfg: Config) throws {
        if cfg.folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ConfigError("a pasta não pode ficar vazia")
        }
        try validateUniqueHotkeys(cfg)
        try validateUniqueToolKeys(cfg)
    }

    public static func isAllowedToolKey(_ keyCode: UInt32) -> Bool {
        let disallowed: Set<UInt32> = [KeyCodeMap.keyF10, KeyCodeMap.keyF13, KeyCodeMap.key1, KeyCodeMap.key2]
        if disallowed.contains(keyCode) { return false }
        return KeyCodeMap.name(for: keyCode) != "?"
    }

    public static func parseCombo(_ text: String, line: Int = 0, requireModifier: Bool = false) throws -> KeyCombo {
        let prefix = line > 0 ? "linha \(line): " : ""
        let parts = text.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var mods: KeyModifiers = []
        var foundKey: UInt32? = nil

        for part in parts {
            let low = part.lowercased()
            switch low {
            case "ctrl", "control":
                mods.insert(.ctrl)
            case "shift":
                mods.insert(.shift)
            case "alt", "option", "opt":
                mods.insert(.alt)
            case "cmd", "command", "win", "super":
                mods.insert(.cmd)
            default:
                guard let code = KeyCodeMap.code(for: part) else {
                    throw ConfigError("\(prefix)tecla desconhecida \"\(part)\"")
                }
                if foundKey != nil {
                    throw ConfigError("\(prefix)\"\(text)\" tem mais de uma tecla")
                }
                foundKey = code
            }
        }

        guard let key = foundKey else {
            throw ConfigError("\(prefix)falta a tecla em \"\(text)\"")
        }
        if requireModifier && mods.isEmpty {
            throw ConfigError("\(prefix)o atalho precisa de um modificador")
        }
        return KeyCombo(modifiers: mods, keyCode: key)
    }

    private static func parseEditorCombo(_ text: String, line: Int) throws -> KeyCombo {
        let combo = try parseCombo(text, line: line, requireModifier: false)
        let allowed = combo.modifiers.intersection([.cmd, .ctrl, .alt])
        if allowed.isEmpty {
            throw ConfigError("linha \(line): o atalho do editor precisa de Cmd, Ctrl ou Alt")
        }
        return combo
    }

    private static func parseToolKey(_ text: String, line: Int) throws -> UInt32 {
        let combo = try parseCombo(text, line: line, requireModifier: false)
        if !combo.modifiers.isEmpty {
            throw ConfigError("linha \(line): a tecla de ferramenta não aceita modificador")
        }
        let disallowed: Set<UInt32> = [KeyCodeMap.keyF10, KeyCodeMap.keyF13, KeyCodeMap.key1, KeyCodeMap.key2]
        if disallowed.contains(combo.keyCode) {
            throw ConfigError("linha \(line): a tecla \(KeyCodeMap.name(for: combo.keyCode)) não serve para ferramenta")
        }
        return combo.keyCode
    }

    private static func parseWheel(_ text: String, line: Int) throws -> WheelMode {
        let compact = text.lowercased().filter { !$0.isWhitespace }
        switch compact {
        case "roda": return .plain
        case "ctrl+roda", "cmd+roda": return .ctrl
        case "shift+roda": return .shift
        default:
            throw ConfigError("linha \(line): o zoom é roda, ctrl+roda, shift+roda")
        }
    }

    private static func parseYes(_ text: String, line: Int) throws -> Bool {
        switch text.lowercased() {
        case "sim", "s", "yes", "true", "1": return true
        case "nao", "não", "n", "no", "false", "0": return false
        default:
            throw ConfigError("linha \(line): use sim ou nao, e não \"\(text)\"")
        }
    }

    private static func validateUniqueHotkeys(_ cfg: Config) throws {
        let list: [(String, KeyCombo)] = [
            ("captura_tela", cfg.captureScreen),
            ("captura_area", cfg.captureRegion),
            ("captura_editor", cfg.captureEditor),
            ("captura_texto", cfg.captureText),
            ("copiar", cfg.copy),
            ("salvar", cfg.save),
            ("desfazer", cfg.undo),
            ("refazer", cfg.redo)
        ]
        var seen: [KeyCombo: String] = [:]
        for (name, combo) in list {
            if let existing = seen[combo] {
                throw ConfigError("\(combo.displayString) está em \(existing) e em \(name)")
            }
            seen[combo] = name
        }
    }

    private static func validateUniqueToolKeys(_ cfg: Config) throws {
        var seen: [UInt32: String] = [:]
        for tool in Tool.allCases {
            let code = cfg.keyCode(for: tool)
            if let existing = seen[code] {
                throw ConfigError("a tecla \(KeyCodeMap.name(for: code)) está em \(existing) e em \(tool.configKey)")
            }
            seen[code] = tool.configKey
        }
    }

    /// Rewrites only the `alinhar_bordas` line in an existing INI file, preserving user comments and formatting.
    public static func textWithSnap(_ rawText: String, snap: Bool) -> String {
        let replacement = "alinhar_bordas = \(snap ? "sim" : "nao")"
        let newline = rawText.contains("\r\n") ? "\r\n" : "\n"
        var lines = rawText.components(separatedBy: newline)
        let hadTrailingNewline = rawText.hasSuffix(newline)
        if hadTrailingNewline && lines.last == "" {
            lines.removeLast()
        }
        var replaced = false
        for i in 0..<lines.count {
            let line = lines[i]
            let noComment = stripComment(line)
            if let eq = noComment.firstIndex(of: "=") {
                let key = noComment[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
                if key == "alinhar_bordas" {
                    lines[i] = replacement
                    replaced = true
                    break
                }
            }
        }
        if !replaced {
            lines.append(replacement)
        }
        return lines.joined(separator: newline) + newline
    }
}

// MARK: - System Hotkey Conflict Matching

public struct SystemHotKeyEntry: Equatable, Sendable {
    public let keyCode: UInt32
    public let modifiers: KeyModifiers
    public let enabled: Bool
    public let sourceName: String?

    public init(keyCode: UInt32, modifiers: KeyModifiers, enabled: Bool, sourceName: String? = nil) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.enabled = enabled
        self.sourceName = sourceName
    }
}

public struct HotKeyConflict: Equatable, Sendable {
    public let actionName: String
    public let configKey: String
    public let combo: KeyCombo
    public let systemDescription: String?

    public init(actionName: String, configKey: String, combo: KeyCombo, systemDescription: String? = nil) {
        self.actionName = actionName
        self.configKey = configKey
        self.combo = combo
        self.systemDescription = systemDescription
    }

    /// Human-readable line identifying the VShot action, conflicting shortcut, and macOS shortcut name/category.
    public var detailedLine: String {
        if let desc = systemDescription, !desc.isEmpty {
            return "\(actionName) — conflito com \(combo.displayString): \(desc)"
        }
        return "\(actionName) — conflito com \(combo.displayString)"
    }
}

public enum HotKeyConflictDetector {
    /// Official macOS (pt-BR) `Categoria → Nome do atalho` descriptions indexed by `AppleSymbolicHotKeys` ID.
    public static let symbolicHotKeyNames: [String: String] = [
        // Capturas de Tela
        "28": "Capturas de Tela → Salvar imagem da tela como arquivo",
        "29": "Capturas de Tela → Copiar tela para área de transferência",
        "30": "Capturas de Tela → Salvar seleção como arquivo",
        "31": "Capturas de Tela → Copiar seleção para área de transferência",
        "184": "Capturas de Tela → Opções de captura de tela e gravação",
        "181": "Capturas de Tela → Salvar a imagem da Touch Bar como um arquivo",
        "182": "Capturas de Tela → Copiar a imagem da Touch Bar para a área de transferência",
        "261": "Capturas de Tela → Pergunte à Siri sobre área selecionada",
        "263": "Capturas de Tela → Pergunte à Siri sobre a janela ativa",
        // Spotlight
        "64": "Spotlight → Mostrar busca do Spotlight",
        "65": "Spotlight → Mostrar janela de busca do Finder",
        // Layouts de Teclado
        "60": "Layouts de Teclado → Selecionar o layout do teclado anterior",
        "61": "Layouts de Teclado → Selecionar o próximo layout no menu Entrada",
        // Mission Control
        "32": "Mission Control → Mission Control",
        "33": "Mission Control → Janelas do aplicativo",
        "36": "Mission Control → Mostrar Mesa",
        "79": "Mission Control → Mover para a esquerda um Space",
        "81": "Mission Control → Mover para a direita um Space",
        "118": "Mission Control → Ir para a Mesa 1",
        "119": "Mission Control → Ir para a Mesa 2",
        "120": "Mission Control → Ir para a Mesa 3",
        "121": "Mission Control → Ir para a Mesa 4",
        // Launchpad e Dock
        "52": "Launchpad e Dock → Ativar/desativar Ocultação do Dock",
        // Teclado
        "7": "Teclado → Mover o foco para a barra de menus",
        "8": "Teclado → Mover o foco para o Dock",
        "9": "Teclado → Mover o foco para a janela ativa ou próxima janela",
        "10": "Teclado → Mover o foco para a barra de ferramentas da janela",
        "11": "Teclado → Mover o foco para a janela flutuante",
        "12": "Teclado → Ativar ou desativar o acesso ao teclado",
        "13": "Teclado → Alterar a maneira que a tabulação move o foco",
        "27": "Teclado → Mover o foco para a próxima janela",
        "57": "Teclado → Mover o foco para os menus de estado",
        // Atalhos de Apps
        "98": "Atalhos de Apps → Mostrar menu de Ajuda",
        // Acessibilidade
        "15": "Acessibilidade → Ativar ou desativar o zoom",
        "17": "Acessibilidade → Ampliar",
        "19": "Acessibilidade → Reduzir",
        "21": "Acessibilidade → Inverter cores",
        "25": "Acessibilidade → Aumentar contraste",
        "26": "Acessibilidade → Diminuir contraste",
        "59": "Acessibilidade → Ativar ou desativar o VoiceOver",
        "162": "Acessibilidade → Mostrar Controles de Acessibilidade",
        // Janelas
        "233": "Janelas → Minimizar"
    ]

    /// Factory-default macOS shortcut descriptions keyed by `KeyCombo`, used when `CopySymbolicHotKeys`
    /// reports an unmodified OS default that is not yet persisted in `com.apple.symbolichotkeys.plist`.
    public static let defaultSystemHotKeyNames: [KeyCombo: String] = [
        // Capturas de Tela
        KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key3): "Capturas de Tela → Salvar imagem da tela como arquivo",
        KeyCombo(modifiers: [.cmd, .ctrl, .shift], keyCode: KeyCodeMap.key3): "Capturas de Tela → Copiar tela para área de transferência",
        KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key4): "Capturas de Tela → Salvar seleção como arquivo",
        KeyCombo(modifiers: [.cmd, .ctrl, .shift], keyCode: KeyCodeMap.key4): "Capturas de Tela → Copiar seleção para área de transferência",
        KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key5): "Capturas de Tela → Opções de captura de tela e gravação",
        KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key6): "Capturas de Tela → Pergunte à Siri sobre área selecionada",
        KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key7): "Capturas de Tela → Salvar a imagem da Touch Bar como um arquivo",
        KeyCombo(modifiers: [.cmd, .ctrl, .shift], keyCode: KeyCodeMap.key7): "Capturas de Tela → Copiar a imagem da Touch Bar para a área de transferência",
        // Spotlight
        KeyCombo(modifiers: [.cmd], keyCode: KeyCodeMap.keySpace): "Spotlight → Mostrar busca do Spotlight",
        KeyCombo(modifiers: [.cmd, .alt], keyCode: KeyCodeMap.keySpace): "Spotlight → Mostrar janela de busca do Finder",
        // Layouts de Teclado
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keySpace): "Layouts de Teclado → Selecionar o layout do teclado anterior",
        KeyCombo(modifiers: [.ctrl, .alt], keyCode: KeyCodeMap.keySpace): "Layouts de Teclado → Selecionar o próximo layout no menu Entrada",
        // Mission Control
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyUpArrow): "Mission Control → Mission Control",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyDownArrow): "Mission Control → Janelas do aplicativo",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyLeftArrow): "Mission Control → Mover para a esquerda um Space",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyRightArrow): "Mission Control → Mover para a direita um Space",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.key1): "Mission Control → Ir para a Mesa 1",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.key2): "Mission Control → Ir para a Mesa 2",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.key3): "Mission Control → Ir para a Mesa 3",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.key4): "Mission Control → Ir para a Mesa 4",
        // Launchpad e Dock
        KeyCombo(modifiers: [.cmd, .alt], keyCode: KeyCodeMap.keyD): "Launchpad e Dock → Ativar/desativar Ocultação do Dock",
        // Teclado
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF1): "Teclado → Ativar ou desativar o acesso ao teclado",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF2): "Teclado → Mover o foco para a barra de menus",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF3): "Teclado → Mover o foco para o Dock",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF4): "Teclado → Mover o foco para a janela ativa ou próxima janela",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF5): "Teclado → Mover o foco para a barra de ferramentas da janela",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF6): "Teclado → Mover o foco para a janela flutuante",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF7): "Teclado → Alterar a maneira que a tabulação move o foco",
        KeyCombo(modifiers: [.ctrl], keyCode: KeyCodeMap.keyF8): "Teclado → Mover o foco para os menus de estado",
        KeyCombo(modifiers: [.cmd], keyCode: KeyCodeMap.keyGrave): "Teclado → Mover o foco para a próxima janela",
        // Atalhos de Apps
        KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.keySlash): "Atalhos de Apps → Mostrar menu de Ajuda",
        // Acessibilidade
        KeyCombo(modifiers: [.cmd, .alt], keyCode: KeyCodeMap.key8): "Acessibilidade → Ativar ou desativar o zoom",
        KeyCombo(modifiers: [.cmd, .alt], keyCode: KeyCodeMap.keyEqual): "Acessibilidade → Ampliar",
        KeyCombo(modifiers: [.cmd, .alt], keyCode: KeyCodeMap.keyMinus): "Acessibilidade → Reduzir",
        KeyCombo(modifiers: [.cmd, .ctrl, .alt], keyCode: KeyCodeMap.key8): "Acessibilidade → Inverter cores",
        KeyCombo(modifiers: [.cmd, .ctrl, .alt], keyCode: KeyCodeMap.keyPeriod): "Acessibilidade → Aumentar contraste",
        KeyCombo(modifiers: [.cmd, .ctrl, .alt], keyCode: KeyCodeMap.keyComma): "Acessibilidade → Diminuir contraste",
        KeyCombo(modifiers: [.cmd], keyCode: KeyCodeMap.keyF5): "Acessibilidade → Ativar ou desativar o VoiceOver",
        KeyCombo(modifiers: [.cmd, .alt], keyCode: KeyCodeMap.keyF5): "Acessibilidade → Mostrar Controles de Acessibilidade",
        // Janelas
        KeyCombo(modifiers: [.cmd], keyCode: KeyCodeMap.keyM): "Janelas → Minimizar"
    ]

    public static func symbolicHotKeyName(forID id: String) -> String {
        symbolicHotKeyNames[id] ?? "Atalho do macOS (#\(id))"
    }

    public static func defaultSystemHotKeyName(for combo: KeyCombo) -> String {
        defaultSystemHotKeyNames[combo] ?? "Atalho de Teclado do macOS"
    }

    public static func findConflicts(config: Config, systemHotKeys: [SystemHotKeyEntry]) -> [HotKeyConflict] {
        var enabledMap: [KeyCombo: String] = [:]
        for entry in systemHotKeys where entry.enabled {
            let combo = KeyCombo(modifiers: entry.modifiers, keyCode: entry.keyCode)
            if enabledMap[combo] == nil || (enabledMap[combo]?.isEmpty ?? true) {
                enabledMap[combo] = entry.sourceName ?? ""
            }
        }
        let configured: [(String, String, KeyCombo)] = [
            ("Capturar tela", "captura_tela", config.captureScreen),
            ("Capturar área", "captura_area", config.captureRegion),
            ("Capturar e editar", "captura_editor", config.captureEditor),
            ("Capturar texto", "captura_texto", config.captureText)
        ]
        return configured.compactMap { (label, key, combo) in
            guard let desc = enabledMap[combo] else { return nil }
            return HotKeyConflict(
                actionName: label,
                configKey: key,
                combo: combo,
                systemDescription: desc.isEmpty ? nil : desc
            )
        }
    }

    /// Parses Apple key equivalent syntax used in NSUserKeyEquivalents & pbs NSServicesStatus
    /// (`^` = Ctrl, `$` = Shift, `~` = Option, `@` = Cmd, followed by key character, e.g. `^$1` or `@$3`).
    public static func parseAppleKeyEquivalent(_ raw: String) -> KeyCombo? {
        guard !raw.isEmpty else { return nil }
        var mods: KeyModifiers = []
        var idx = raw.startIndex
        while idx < raw.endIndex {
            let ch = raw[idx]
            switch ch {
            case "^": mods.insert(.ctrl)
            case "$": mods.insert(.shift)
            case "~": mods.insert(.alt)
            case "@": mods.insert(.cmd)
            default:
                let rest = String(raw[idx...])
                guard rest.count == 1, let first = rest.first else { return nil }
                if first.isUppercase && first.isLetter {
                    mods.insert(.shift)
                }
                guard let code = KeyCodeMap.code(for: String(first)) else { return nil }
                return KeyCombo(modifiers: mods, keyCode: code)
            }
            idx = raw.index(after: idx)
        }
        return nil
    }
}
