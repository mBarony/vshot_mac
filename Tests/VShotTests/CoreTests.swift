import Foundation
import CoreGraphics
import AppKit
import Testing
@testable import VShotCore

@Suite("Core Tests")
struct CoreTests {
    // MARK: - Config Tests

    @Test func configDefaultRoundTripAndBOM() throws {
        let def = Config.default
        #expect(def.autostart == true)
        #expect(def.folder == "~/Pictures/VShot")
        #expect(def.resolvedFolder(baseDirectory: Config.standardPicturesDirectory).path.hasSuffix("/Pictures/VShot"))
        let serialized = def.serialize()
        let parsed = try Config.parse(serialized)
        #expect(parsed == def)

        // With UTF-8 BOM (as Notepad/TextEdit might insert)
        let parsedBOM = try Config.parse("\u{FEFF}" + serialized)
        #expect(parsedBOM == def)
    }

    @Test func systemHotKeyConflictDetection() {
        var cfg = Config.default
        cfg.captureRegion = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key3)
        cfg.captureEditor = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key4)

        let systemKeys: [SystemHotKeyEntry] = [
            // Enabled Cmd+Shift+3 -> MUST conflict with sourceName preserved
            SystemHotKeyEntry(keyCode: KeyCodeMap.key3, modifiers: [.cmd, .shift], enabled: true, sourceName: HotKeyConflictDetector.symbolicHotKeyName(forID: "28")),
            // Disabled Cmd+Shift+4 -> MUST NOT conflict
            SystemHotKeyEntry(keyCode: KeyCodeMap.key4, modifiers: [.cmd, .shift], enabled: false, sourceName: HotKeyConflictDetector.symbolicHotKeyName(forID: "30")),
            // Unrelated enabled Cmd+Shift+5 -> MUST NOT conflict
            SystemHotKeyEntry(keyCode: KeyCodeMap.key5, modifiers: [.cmd, .shift], enabled: true)
        ]

        let conflicts = HotKeyConflictDetector.findConflicts(config: cfg, systemHotKeys: systemKeys)
        #expect(conflicts.count == 1)
        #expect(conflicts[0].configKey == "captura_area")
        #expect(conflicts[0].combo == KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key3))
        #expect(conflicts[0].systemDescription == "Capturas de Tela → Salvar imagem da tela como arquivo")
        #expect(conflicts[0].detailedLine == "Capturar área — conflito com Cmd+Shift+3: Capturas de Tela → Salvar imagem da tela como arquivo")

        // Verify factory default combo fallback (used for CopySymbolicHotKeys entries missing from plist)
        let cmdShift4 = KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key4)
        #expect(HotKeyConflictDetector.defaultSystemHotKeyName(for: cmdShift4) == "Capturas de Tela → Salvar seleção como arquivo")
        #expect(HotKeyConflictDetector.symbolicHotKeyName(forID: "30") == "Capturas de Tela → Salvar seleção como arquivo")
        #expect(HotKeyConflictDetector.defaultSystemHotKeyName(for: KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key9)) == "Atalho de Teclado do macOS")

        // Verify Apple key equivalent parsing (NSUserKeyEquivalents / pbs Services)
        #expect(HotKeyConflictDetector.parseAppleKeyEquivalent("^$1") == KeyCombo(modifiers: [.ctrl, .shift], keyCode: KeyCodeMap.key1))
        #expect(HotKeyConflictDetector.parseAppleKeyEquivalent("@$3") == KeyCombo(modifiers: [.cmd, .shift], keyCode: KeyCodeMap.key3))
        #expect(HotKeyConflictDetector.parseAppleKeyEquivalent("~@a") == KeyCombo(modifiers: [.alt, .cmd], keyCode: KeyCodeMap.keyA))
    }

    @Test func configCustomValuesAndCaseInsensitivity() throws {
        let ini = """
        # hash comment
        ; legacy semicolon comment
        captura_tela = ctrl + alt + f1
        captura_area = SHIFT + Win + 9
        captura_editor = Control + Shift + E
        captura_texto = Alt + F12
        capturar_todos_monitores = SIM
        copiar = Ctrl + C
        salvar = Alt + S
        desfazer = Cmd + Z
        refazer = Cmd + Y
        zoom = shift + roda
        pasta = /tmp/minhas_capturas
        iniciar_com_macos = sim
        alinhar_bordas = nao
        """
        let cfg = try Config.parse(ini)
        #expect(cfg.captureScreen.displayString == "Ctrl+Alt+F1")
        #expect(cfg.captureRegion.displayString == "Cmd+Shift+9")
        #expect(cfg.captureAllMonitors == true)
        #expect(cfg.zoom == .shift)
        #expect(cfg.folder == "/tmp/minhas_capturas")
        #expect(cfg.autostart == true)
        #expect(cfg.snapEdges == false)
    }

    @Test func configValidationErrors() {
        #expect(throws: ConfigError.self) { _ = try Config.parse("sem_igual") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("opcao_falsa = 1") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("captura_tela = Ctrl+Shift") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("captura_tela = Ctrl+A+B") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("copiar = C") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("seta = 1") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("seta = R\nretangulo = R") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("captura_tela = Ctrl+Shift+3\ncaptura_area = Ctrl+Shift+3") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("pasta =   ") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("zoom = alt+roda") }
        #expect(throws: ConfigError.self) { _ = try Config.parse("alinhar_bordas = talvez") }
    }

    @Test func configTextWithSnapPreservesComments() {
        let raw = "# meu comentario\npasta = fotos\nalinhar_bordas = sim\n"
        let updated = Config.textWithSnap(raw, snap: false)
        #expect(updated.contains("# meu comentario"))
        #expect(updated.contains("pasta = fotos"))
        #expect(updated.contains("alinhar_bordas = nao"))
        #expect(!updated.contains("alinhar_bordas = sim"))
    }

    // MARK: - SVG Parser & Icons Tests

    @Test func svgAttributeWholeNameMatching() {
        let tag = #"path stroke-width="1.5" stroke="currentColor" fill="none" d="M1 2""#
        #expect(SVGParser.attrString(tag, name: "stroke-width") == "1.5")
        #expect(SVGParser.attrString(tag, name: "stroke") == "currentColor")
        #expect(SVGParser.attrString(tag, name: "fill") == "none")
    }

    @Test func svgTightNumbersAndArcConversion() {
        let path = SVGParser.parsePathData("m10.7 10.4 1.6-1.4v6.6")
        #expect(!path.isEmpty)
        let box = path.boundingBoxOfPath
        #expect(abs(box.minX - 10.7) < 0.05)
        #expect(abs(box.maxX - 12.3) < 0.05)
        #expect(abs(box.minY - 9.0) < 0.05)
        #expect(abs(box.maxY - 15.6) < 0.05)

        // 270-degree large arc on radius-10 circle
        let segs = SVGParser.arcToBeziers(x1: 10, y1: 0, rx: 10, ry: 10, rotationDeg: 0, largeArc: true, sweep: true, x2: 0, y2: -10)
        #expect(segs.count == 3)
        #expect(abs(segs.last!.end.x - 0) < 0.001)
        #expect(abs(segs.last!.end.y - (-10)) < 0.001)

        // Undersized radii stretch cleanly without NaN
        let stretched = SVGParser.arcToBeziers(x1: 0, y1: 0, rx: 1, ry: 1, rotationDeg: 0, largeArc: false, sweep: true, x2: 20, y2: 0)
        #expect(!stretched.isEmpty)
        #expect(!stretched[0].c1.x.isNaN)
        #expect(abs(stretched.last!.end.x - 20) < 0.001)
    }

    @Test func embeddedIconsLoadAndDraw() throws {
        let required = ["copy", "save", "snap"] + Tool.allCases.map(\.iconName)
        let ctx = try #require(Renderer.makeContext(width: 48, height: 48))
        for name in required {
            let icon = try #require(IconBank.shared.icon(named: name), "Missing embedded icon: \(name)")
            #expect(!icon.items.isEmpty)
            icon.draw(in: ctx, at: CGPoint(x: 4, y: 4), size: 24, color: .white)
        }
    }

    // MARK: - Color Picker Tests

    @Test func colorPickerAllEightFormats() {
        let yellow = VColor(hex: 0xFFC200)
        #expect(ColorPicker.format(yellow, index: 0) == "#FFC200")
        #expect(ColorPicker.format(yellow, index: 1) == "FFC200")
        #expect(ColorPicker.format(yellow, index: 2) == "rgba(255, 194, 0, 1)")
        #expect(ColorPicker.format(yellow, index: 3) == "(1.00, 0.76, 0.00)")
        #expect(ColorPicker.format(yellow, index: 4) == "0xFFFFC200")
        #expect(ColorPicker.format(yellow, index: 5) == "UIColor(red: 1.00, green: 0.76, blue: 0.00, alpha: 1.00)")
        #expect(ColorPicker.format(yellow, index: 6) == "Color.FromArgb(255, 255, 194, 0)")

        // Pure red against CSS Color 4 OKLCH spec: oklch(0.628 0.258 29.2)
        #expect(ColorPicker.format(VColor(hex: 0xFF0000), index: 7) == "oklch(0.628 0.258 29.2)")
    }

    @Test func darkestPixelSearchRadius() throws {
        let ctx = try #require(Renderer.makeContext(width: 100, height: 100))
        ctx.setFillColor(VColor.white.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.setFillColor(VColor(r: 20, g: 30, b: 40).cgColor())
        ctx.fill(CGRect(x: 58, y: 50, width: 1, height: 1))
        ctx.setFillColor(VColor.black.cgColor())
        ctx.fill(CGRect(x: 80, y: 50, width: 1, height: 1))

        let img = try #require(ctx.makeImage())
        let surface = try #require(PixelSurface(image: img))
        let found = try #require(surface.darkestPixel(around: 50, 50, reach: 10))
        #expect(found == VColor(r: 20, g: 30, b: 40))
    }

    // MARK: - Storage Tests

    @Test func storageSavePNGAndCollisionSuffixes() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vshot_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let ctx = try #require(Renderer.makeContext(width: 20, height: 10))
        ctx.setFillColor(VColor(hex: 0x123456).cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 10))
        let img = try #require(ctx.makeImage())

        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let p1 = try Storage.savePNG(img, to: tmpDir, now: fixedDate)
        let p2 = try Storage.savePNG(img, to: tmpDir, now: fixedDate)
        let p3 = try Storage.savePNG(img, to: tmpDir, now: fixedDate)

        #expect(p1.lastPathComponent.hasSuffix(".png"))
        #expect(p2.lastPathComponent.hasSuffix("_1.png"))
        #expect(p3.lastPathComponent.hasSuffix("_2.png"))

        let data = try Data(contentsOf: p1)
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(rep.pixelsWide == 20)
        #expect(rep.pixelsHigh == 10)
        let loaded = try #require(rep.cgImage)
        let surface = try #require(PixelSurface(image: loaded))
        #expect(surface.pixel(at: 5, 5) == VColor(hex: 0x123456))
    }

    // MARK: - Text Recognition Utility Tests

    @Test func joinedLinesAndShortened() {
        #expect(TextRecognition.joinedLines("  primeira linha  \n\n  segunda linha \r\n terceira ") == "primeira linha segunda linha terceira")

        let longText = String(repeating: "ã", count: 150)
        let short = TextRecognition.shortened(longText, limit: 120)
        #expect(short.unicodeScalars.count == 121)
        #expect(short.hasSuffix("…"))
    }
}
