import Foundation
import AppKit
import Carbon
import VShotCore

// MARK: - Global System Hotkeys via Carbon RegisterEventHotKey (Zero Accessibility Permission Needed)

public enum HotKeyID: UInt32, CaseIterable {
    case screen = 1
    case region = 2
    case editor = 3
    case text = 4
}

public struct HotKeyError: Error, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

final class HotKeyManager {
    private static let signature: OSType = 0x56534854 // 'VSHT'
    private var refs: [HotKeyID: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private let onTrigger: (HotKeyID) -> Void

    init(onTrigger: @escaping (HotKeyID) -> Void) {
        self.onTrigger = onTrigger
        installHandler()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, eventRef, userData) -> OSStatus in
                guard let userData = userData, let eventRef = eventRef else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if status == noErr, hotKeyID.signature == HotKeyManager.signature, let id = HotKeyID(rawValue: hotKeyID.id) {
                    DispatchQueue.main.async {
                        manager.onTrigger(id)
                    }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
    }

    func registerAll(config: Config) throws {
        let bindings: [(HotKeyID, KeyCombo)] = [
            (.screen, config.captureScreen),
            (.region, config.captureRegion),
            (.editor, config.captureEditor),
            (.text, config.captureText)
        ]

        var newlyRegistered: [(HotKeyID, EventHotKeyRef)] = []
        for (id, combo) in bindings {
            let carbonID = EventHotKeyID(signature: Self.signature, id: id.rawValue)
            var ref: EventHotKeyRef?
            let mods = Self.carbonModifiers(combo.modifiers)
            let status = RegisterEventHotKey(
                combo.keyCode,
                mods,
                carbonID,
                GetApplicationEventTarget(),
                OptionBits(kEventHotKeyExclusive),
                &ref
            )
            if status != noErr || ref == nil {
                for (_, prevRef) in newlyRegistered {
                    UnregisterEventHotKey(prevRef)
                }
                throw HotKeyError("\(combo.displayString) já está em uso por outro programa, ou repetido na configuração")
            }
            newlyRegistered.append((id, ref!))
        }

        for (id, ref) in newlyRegistered {
            refs[id] = ref
        }
    }

    func unregisterAll() {
        for (_, ref) in refs {
            UnregisterEventHotKey(ref)
        }
        refs.removeAll()
    }

    private static func carbonModifiers(_ mods: KeyModifiers) -> UInt32 {
        var result: UInt32 = 0
        if mods.contains(.cmd)   { result |= UInt32(cmdKey) }
        if mods.contains(.shift) { result |= UInt32(shiftKey) }
        if mods.contains(.alt)   { result |= UInt32(optionKey) }
        if mods.contains(.ctrl)  { result |= UInt32(controlKey) }
        return result
    }

    private static func keyModifiers(fromCarbon raw: UInt32) -> KeyModifiers {
        var mods: KeyModifiers = []
        if (raw & UInt32(cmdKey)) != 0     { mods.insert(.cmd) }
        if (raw & UInt32(shiftKey)) != 0   { mods.insert(.shift) }
        if (raw & UInt32(optionKey)) != 0  { mods.insert(.alt) }
        if (raw & UInt32(controlKey)) != 0 { mods.insert(.ctrl) }
        return mods
    }

    private static func keyModifiers(fromNSEvent raw: UInt32) -> KeyModifiers {
        var mods: KeyModifiers = []
        if (raw & 0x100000) != 0 { mods.insert(.cmd) }
        if (raw & 0x020000) != 0 { mods.insert(.shift) }
        if (raw & 0x080000) != 0 { mods.insert(.alt) }
        if (raw & 0x040000) != 0 { mods.insert(.ctrl) }
        return mods
    }

    private static let functionKeyCodes: Set<UInt32> = [
        KeyCodeMap.keyF1, KeyCodeMap.keyF2, KeyCodeMap.keyF3, KeyCodeMap.keyF4,
        KeyCodeMap.keyF5, KeyCodeMap.keyF6, KeyCodeMap.keyF7, KeyCodeMap.keyF8,
        KeyCodeMap.keyF9, KeyCodeMap.keyF10, KeyCodeMap.keyF11, KeyCodeMap.keyF12,
        KeyCodeMap.keyF13, KeyCodeMap.keyF14, KeyCodeMap.keyF15, KeyCodeMap.keyF16,
        KeyCodeMap.keyF17, KeyCodeMap.keyF18, KeyCodeMap.keyF19, KeyCodeMap.keyF20,
        KeyCodeMap.keyLeftArrow, KeyCodeMap.keyRightArrow, KeyCodeMap.keyUpArrow, KeyCodeMap.keyDownArrow
    ]

    private static let symbolicHotKeyNames: [String: String] = [
        "28": "Captura de tela como arquivo (macOS)",
        "29": "Copiar captura de tela (macOS)",
        "30": "Captura de área como arquivo (macOS)",
        "31": "Copiar captura de área (macOS)",
        "184": "Opções de captura de tela e gravação (macOS)",
        "64": "Busca do Spotlight (macOS)",
        "65": "Janela de busca do Finder (macOS)",
        "60": "Fonte de entrada anterior (macOS)",
        "61": "Próxima fonte de entrada (macOS)",
        "32": "Mission Control (macOS)",
        "33": "Janelas do aplicativo (macOS)",
        "79": "Mover um espaço à esquerda (macOS)",
        "81": "Mover um espaço à direita (macOS)",
        "118": "Alternar para Mesa 1 (macOS)",
        "119": "Alternar para Mesa 2 (macOS)",
        "120": "Alternar para Mesa 3 (macOS)",
        "121": "Alternar para Mesa 4 (macOS)"
    ]

    /// Aggregates active macOS system hotkeys from fresh OS sources:
    /// 1. Direct read of `~/Library/Preferences/com.apple.symbolichotkeys.plist` (named entries, zero stale cache)
    /// 2. Carbon `CopySymbolicHotKeys` (live WindowServer state, including unmodified OS defaults)
    /// 3. `NSGlobalDomain` `NSUserKeyEquivalents` & `pbs` `NSServicesStatus` (custom App & Services shortcuts)
    static func systemConflicts(for config: Config) -> [HotKeyConflict] {
        var entries: [SystemHotKeyEntry] = []

        // 1. Direct fresh read of com.apple.symbolichotkeys.plist for human-readable descriptions
        let symPlistURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")
        var disabledFromPlist = Set<KeyCombo>()

        if let data = try? Data(contentsOf: symPlistURL),
           let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let symDict = root["AppleSymbolicHotKeys"] as? [String: Any] {
            let nsFnMask: UInt32 = 0x800000
            for (idKey, val) in symDict {
                guard let entry = val as? [String: Any],
                      let value = entry["value"] as? [String: Any],
                      let params = value["parameters"] as? [NSNumber],
                      params.count >= 3 else {
                    continue
                }
                let enabled = (entry["enabled"] as? NSNumber)?.boolValue ?? false
                let code = params[1].uint32Value
                let rawMods = params[2].uint32Value
                guard code != 65535 else { continue }
                if (rawMods & nsFnMask) != 0 && !functionKeyCodes.contains(code) {
                    continue
                }
                let mods = keyModifiers(fromNSEvent: rawMods)
                if enabled {
                    entries.append(SystemHotKeyEntry(
                        keyCode: code,
                        modifiers: mods,
                        enabled: true,
                        sourceName: symbolicHotKeyNames[idKey] ?? "Atalho do macOS (#\(idKey))"
                    ))
                } else {
                    disabledFromPlist.insert(KeyCombo(modifiers: mods, keyCode: code))
                }
            }
        }

        // 2. Carbon CopySymbolicHotKeys (live WindowServer active shortcuts, catches factory defaults not yet in plist)
        var cfArray: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&cfArray) == noErr,
           let rawList = cfArray?.takeRetainedValue() as? [[String: Any]] {
            let mask = UInt32(cmdKey | shiftKey | optionKey | controlKey)
            let fnMask: UInt32 = 0x20000
            for dict in rawList {
                let enabled = (dict["kHISymbolicHotKeyEnabled"] as? NSNumber)?.boolValue ?? false
                guard enabled,
                      let code = (dict["kHISymbolicHotKeyCode"] as? NSNumber)?.uint32Value,
                      code != 65535,
                      let rawMods = (dict["kHISymbolicHotKeyModifiers"] as? NSNumber)?.uint32Value else {
                    continue
                }
                if (rawMods & fnMask) != 0 && !functionKeyCodes.contains(code) {
                    continue
                }
                let mods = keyModifiers(fromCarbon: rawMods & mask)
                let combo = KeyCombo(modifiers: mods, keyCode: code)
                // Respect fresh disk disable if WindowServer hasn't flushed yet
                if disabledFromPlist.contains(combo) { continue }
                entries.append(SystemHotKeyEntry(
                    keyCode: code,
                    modifiers: mods,
                    enabled: true,
                    sourceName: "Atalho de Teclado do macOS"
                ))
            }
        }

        // 3. Global NSUserKeyEquivalents (System Settings -> Keyboard Shortcuts -> App Shortcuts -> All Applications)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        if let globalDomain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain),
           let keyEq = globalDomain["NSUserKeyEquivalents"] as? [String: String] {
            for (menuTitle, raw) in keyEq {
                if let combo = HotKeyConflictDetector.parseAppleKeyEquivalent(raw) {
                    entries.append(SystemHotKeyEntry(
                        keyCode: combo.keyCode,
                        modifiers: combo.modifiers,
                        enabled: true,
                        sourceName: "Atalho de App: \(menuTitle)"
                    ))
                }
            }
        }

        // 4. macOS Services shortcuts (pbs NSServicesStatus)
        CFPreferencesAppSynchronize("pbs" as CFString)
        if let pbs = UserDefaults(suiteName: "pbs"),
           let services = pbs.dictionary(forKey: "NSServicesStatus") {
            for (svcName, val) in services {
                guard let dict = val as? [String: Any],
                      let raw = dict["key_equivalent"] as? String else { continue }
                let enabledMenu = (dict["enabled_services_menu"] as? NSNumber)?.boolValue ?? true
                let enabledCtx = (dict["enabled_context_menu"] as? NSNumber)?.boolValue ?? true
                guard enabledMenu || enabledCtx else { continue }
                if let combo = HotKeyConflictDetector.parseAppleKeyEquivalent(raw) {
                    entries.append(SystemHotKeyEntry(
                        keyCode: combo.keyCode,
                        modifiers: combo.modifiers,
                        enabled: true,
                        sourceName: "Serviço do macOS: \(svcName)"
                    ))
                }
            }
        }

        return HotKeyConflictDetector.findConflicts(config: config, systemHotKeys: entries)
    }

    /// Opens macOS System Settings directly on Keyboard → Keyboard Shortcuts.
    static func openKeyboardShortcutsSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts",
            "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts"
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}
