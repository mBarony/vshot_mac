import Foundation
import CoreGraphics

// MARK: - Basic Geometry (Top-Left Origin, Integer Pixel Space)

public struct VPoint: Equatable, Hashable, Sendable {
    public var x: Int
    public var y: Int

    public init(_ x: Int = 0, _ y: Int = 0) {
        self.x = x
        self.y = y
    }

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    public var cgPoint: CGPoint { CGPoint(x: Double(x), y: Double(y)) }
}

public struct VRect: Equatable, Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int = 0, y: Int = 0, width: Int = 0, height: Int = 0) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var right: Int { x + width }
    public var bottom: Int { y + height }
    public var midX: Int { x + width / 2 }
    public var midY: Int { y + height / 2 }
    public var center: VPoint { VPoint(x: midX, y: midY) }
    public var cgRect: CGRect { CGRect(x: Double(x), y: Double(y), width: Double(width), height: Double(height)) }
    public var isEmpty: Bool { width <= 0 || height <= 0 }

    public func contains(_ px: Int, _ py: Int) -> Bool {
        px >= x && px < right && py >= y && py < bottom
    }

    public func contains(_ p: VPoint) -> Bool {
        contains(p.x, p.y)
    }

    public func grown(by delta: Int) -> VRect {
        VRect(x: x - delta, y: y - delta, width: width + delta * 2, height: height + delta * 2)
    }

    public func inset(dx: Int, dy: Int) -> VRect {
        VRect(x: x + dx, y: y + dy, width: max(0, width - dx * 2), height: max(0, height - dy * 2))
    }

    public func offset(dx: Int, dy: Int) -> VRect {
        VRect(x: x + dx, y: y + dy, width: width, height: height)
    }

    public func overlap(_ other: VRect) -> VRect {
        let nx = max(x, other.x)
        let ny = max(y, other.y)
        let nr = min(right, other.right)
        let nb = min(bottom, other.bottom)
        return VRect(x: nx, y: ny, width: max(0, nr - nx), height: max(0, nb - ny))
    }

    public func touches(_ other: VRect) -> Bool {
        x <= other.right && right >= other.x && y <= other.bottom && bottom >= other.y
    }

    public static func from(p1: VPoint, p2: VPoint) -> VRect {
        let minX = min(p1.x, p2.x)
        let minY = min(p1.y, p2.y)
        let maxX = max(p1.x, p2.x)
        let maxY = max(p1.y, p2.y)
        return VRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public static func bounds(of points: [VPoint]) -> VRect {
        guard let first = points.first else { return VRect() }
        var minX = first.x, maxX = first.x
        var minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        return VRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

// MARK: - Color (RGB 0x00RRGGBB canonical representation)

public struct VColor: Equatable, Hashable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(hex: UInt32) {
        self.r = UInt8((hex >> 16) & 0xFF)
        self.g = UInt8((hex >> 8) & 0xFF)
        self.b = UInt8(hex & 0xFF)
    }

    public var hex: UInt32 {
        (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
    }

    public func cgColor(alpha: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: alpha)
    }

    public func cgColor(alphaByte: UInt8) -> CGColor {
        cgColor(alpha: CGFloat(alphaByte) / 255.0)
    }

    public static let red = VColor(hex: 0xFF0000)
    public static let orange = VColor(hex: 0xFF8000)
    public static let yellow = VColor(hex: 0xFFD700)
    public static let green = VColor(hex: 0x00C000)
    public static let blue = VColor(hex: 0x0080C0)
    public static let purple = VColor(hex: 0x8010E0)
    public static let black = VColor(hex: 0x000000)
    public static let white = VColor(hex: 0xFFFFFF)
    public static let magenta = VColor(hex: 0xFF00FF)
    public static let backdropDefault = VColor(hex: 0x286EC8)
}

public enum ThemeColors {
    public static let canvas = VColor(hex: 0x202020)
    public static let toolbar = VColor(hex: 0x2D2D2D)
    public static let toolbarText = VColor(hex: 0xD8D8D8)
    public static let toolbarDimText = VColor(hex: 0x909090)
    public static let toolbarIcon = VColor(hex: 0xC8C8C8)
    public static let toolbarIconActive = VColor(hex: 0xFFFFFF)
    public static let toolbarActive = VColor(hex: 0x505050)
    public static let toolbarSeparator = VColor(hex: 0x3C3C3C)
    public static let options = VColor(hex: 0x343434)
    public static let optionsBorder = VColor(hex: 0x565656)
    public static let panelBorder = VColor(hex: 0x474747)
    public static let buttonFace = VColor(hex: 0x3C3C3C)
    public static let wedge = VColor(hex: 0x707070)
    public static let knob = VColor(hex: 0xF0F0F0)
    public static let knobBorder = VColor(hex: 0x202020)
    public static let styleIcon = VColor(hex: 0xD8D8D8)
    public static let styleIconActive = VColor(hex: 0xFFFFFF)
    public static let palette = VColor(hex: 0x262626)
    public static let paletteRing = VColor(hex: 0xFFFFFF)
    public static let pickerRing = VColor(hex: 0x808080)
    public static let handleBorder = VColor(hex: 0x202020)
    public static let handleFill = VColor(hex: 0xFFFFFF)
    public static let guide = VColor(hex: 0xFF00FF)
}

// MARK: - Tool, Style, Shape & Scene

public enum Corner: Int, Equatable, Hashable, Sendable {
    case topLeft = 0
    case topRight
    case bottomRight
    case bottomLeft

    public func mirrored(across: Bool, down: Bool) -> Corner {
        var isRight = (self == .topRight || self == .bottomRight)
        var isBottom = (self == .bottomLeft || self == .bottomRight)
        if across { isRight.toggle() }
        if down { isBottom.toggle() }
        switch (isRight, isBottom) {
        case (false, false): return .topLeft
        case (true, false):  return .topRight
        case (true, true):   return .bottomRight
        case (false, true):  return .bottomLeft
        }
    }

    public static func from(origin: VPoint, cursor: VPoint) -> Corner {
        let right = origin.x > cursor.x
        let bottom = origin.y > cursor.y
        switch (right, bottom) {
        case (false, false): return .topLeft
        case (true, false):  return .topRight
        case (true, true):   return .bottomRight
        case (false, true):  return .bottomLeft
        }
    }
}

public enum Tool: Int, CaseIterable, Equatable, Hashable, Sendable {
    case select = 0
    case arrow
    case text
    case ruler
    case rectangle
    case backdrop
    case freehand
    case magnifier
    case blur
    case highlighter
    case counter
    case oval
    case line

    public var label: String {
        switch self {
        case .select:      return "Selecionar; arraste na imagem para recortar"
        case .arrow:       return "Seta"
        case .text:        return "Texto"
        case .ruler:       return "Régua"
        case .rectangle:   return "Retângulo"
        case .backdrop:    return "Moldura"
        case .freehand:    return "Traço livre"
        case .magnifier:   return "Lupa"
        case .blur:        return "Borrar"
        case .highlighter: return "Marca-texto"
        case .counter:     return "Numerador"
        case .oval:        return "Elipse"
        case .line:        return "Linha"
        }
    }

    public var configKey: String {
        switch self {
        case .select:      return "selecionar"
        case .arrow:       return "seta"
        case .text:        return "texto"
        case .ruler:       return "regua"
        case .rectangle:   return "retangulo"
        case .backdrop:    return "moldura"
        case .freehand:    return "traco_livre"
        case .magnifier:   return "lupa"
        case .blur:        return "borrar"
        case .highlighter: return "marca_texto"
        case .counter:     return "numerador"
        case .oval:        return "elipse"
        case .line:        return "linha"
        }
    }

    public var iconName: String {
        switch self {
        case .select:      return "cursor"
        case .arrow:       return "arrow"
        case .text:        return "text"
        case .ruler:       return "measure"
        case .rectangle:   return "rect"
        case .backdrop:    return "frame"
        case .freehand:    return "pencil"
        case .magnifier:   return "circle-handle"
        case .blur:        return "droplet"
        case .highlighter: return "highlighter"
        case .counter:     return "counter"
        case .oval:        return "ellipse"
        case .line:        return "line"
        }
    }

    public var defaultKeyName: String {
        switch self {
        case .select:      return "V"
        case .arrow:       return "A"
        case .text:        return "T"
        case .ruler:       return "U"
        case .rectangle:   return "R"
        case .backdrop:    return "K"
        case .freehand:    return "D"
        case .magnifier:   return "M"
        case .blur:        return "B"
        case .highlighter: return "H"
        case .counter:     return "C"
        case .oval:        return "O"
        case .line:        return "L"
        }
    }

    public var defaultColor: VColor {
        switch self {
        case .highlighter: return .yellow
        case .backdrop:    return .backdropDefault
        default:           return .red
        }
    }

    public var defaultThickness: Int {
        switch self {
        case .text:        return 5
        case .ruler:       return 2
        case .backdrop:    return 6
        case .blur:        return 6
        case .highlighter: return 12
        case .counter:     return 6
        default:           return 3
        }
    }

    public var isDrawingTool: Bool {
        self != .select && self != .backdrop
    }

    public var isStrokeTool: Bool {
        self == .freehand || self == .highlighter
    }

    public var isDiagonalTool: Bool {
        self == .line || self == .arrow || self == .ruler
    }

    public var isClickTool: Bool {
        self == .counter || self == .text
    }

    public var isSnapTool: Bool {
        switch self {
        case .arrow, .text, .ruler, .rectangle, .magnifier, .blur, .oval, .line:
            return true
        default:
            return false
        }
    }

    public var hasSwatch: Bool {
        self != .blur
    }

    public var isPlainFamily: Bool {
        defaultThickness == 3 && defaultColor == .red
    }

    public static func sameFamily(_ a: Tool, _ b: Tool) -> Bool {
        if a == b { return true }
        return a.isPlainFamily && b.isPlainFamily
    }
}

public enum Head: Int, Equatable, Hashable, Sendable {
    case block = 0
    case tapered
    case simple
    case double
}

public enum Tip: Int, Equatable, Hashable, Sendable {
    case none = 0
    case thin
    case thick
}

public struct StyleField: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let rounded = StyleField(rawValue: 1 << 0)
    public static let filled  = StyleField(rawValue: 1 << 1)
    public static let opaque  = StyleField(rawValue: 1 << 2)
    public static let dashed  = StyleField(rawValue: 1 << 3)
    public static let head    = StyleField(rawValue: 1 << 4)
    public static let erase   = StyleField(rawValue: 1 << 5)
    public static let shadow  = StyleField(rawValue: 1 << 6)
    public static let tip     = StyleField(rawValue: 1 << 7)
}

public struct Style: Equatable, Hashable, Sendable {
    public var tip: Tip = .none
    public var rounded: Bool = false
    public var filled: Bool = false
    public var opaque: Bool = false
    public var dashed: Bool = false
    public var head: Head = .block
    public var erase: Bool = false
    public var shadow: Bool = false

    public init(
        tip: Tip = .none,
        rounded: Bool = false,
        filled: Bool = false,
        opaque: Bool = false,
        dashed: Bool = false,
        head: Head = .block,
        erase: Bool = false,
        shadow: Bool = false
    ) {
        self.tip = tip
        self.rounded = rounded
        self.filled = filled
        self.opaque = opaque
        self.dashed = dashed
        self.head = head
        self.erase = erase
        self.shadow = shadow
    }

    public var fillOpacity: UInt8 {
        opaque ? 255 : 64
    }

    public func applying(_ patch: Style, fields: StyleField) -> Style {
        var s = self
        if fields.contains(.rounded) { s.rounded = patch.rounded }
        if fields.contains(.filled)  { s.filled = patch.filled }
        if fields.contains(.opaque)  { s.opaque = patch.opaque }
        if fields.contains(.dashed)  { s.dashed = patch.dashed }
        if fields.contains(.head)    { s.head = patch.head }
        if fields.contains(.erase)   { s.erase = patch.erase }
        if fields.contains(.shadow)  { s.shadow = patch.shadow }
        if fields.contains(.tip)     { s.tip = patch.tip }
        return s
    }

    public func matches(_ expected: Style, fields: StyleField) -> Bool {
        if fields.contains(.rounded) && rounded != expected.rounded { return false }
        if fields.contains(.filled)  && filled != expected.filled { return false }
        if fields.contains(.opaque)  && opaque != expected.opaque { return false }
        if fields.contains(.dashed)  && dashed != expected.dashed { return false }
        if fields.contains(.head)    && head != expected.head { return false }
        if fields.contains(.erase)   && erase != expected.erase { return false }
        if fields.contains(.shadow)  && shadow != expected.shadow { return false }
        if fields.contains(.tip)     && tip != expected.tip { return false }
        return true
    }
}

public struct StyleButtonDef: Sendable {
    public let index: Int
    public let name: String
    public let value: Style
    public let writes: StyleField
    public let reads: StyleField

    public init(index: Int, name: String, value: Style, writes: StyleField, reads: StyleField) {
        self.index = index
        self.name = name
        self.value = value
        self.writes = writes
        self.reads = reads
    }
}

public enum StyleCatalog {
    public static let buttons: [StyleButtonDef] = [
        StyleButtonDef(index: 0,  name: "Cantos arredondados",       value: Style(rounded: true),                writes: .rounded,             reads: .rounded),
        StyleButtonDef(index: 1,  name: "Cantos retos",              value: Style(rounded: false),               writes: .rounded,             reads: .rounded),
        StyleButtonDef(index: 2,  name: "Só o contorno",             value: Style(filled: false, opaque: false), writes: [.filled, .opaque],   reads: .filled),
        StyleButtonDef(index: 3,  name: "Preenchimento translúcido", value: Style(filled: true, opaque: false),  writes: [.filled, .opaque],   reads: [.filled, .opaque]),
        StyleButtonDef(index: 4,  name: "Traço contínuo",            value: Style(dashed: false),                writes: .dashed,              reads: .dashed),
        StyleButtonDef(index: 5,  name: "Traço pontilhado",          value: Style(dashed: true),                 writes: .dashed,              reads: .dashed),
        StyleButtonDef(index: 6,  name: "Ponta cheia",               value: Style(head: .block),                 writes: .head,                reads: .head),
        StyleButtonDef(index: 7,  name: "Ponta afunilada",           value: Style(head: .tapered),               writes: .head,                reads: .head),
        StyleButtonDef(index: 8,  name: "Ponta simples",             value: Style(head: .simple),                writes: .head,                reads: .head),
        StyleButtonDef(index: 9,  name: "Ponta dupla",               value: Style(head: .double),                writes: .head,                reads: .head),
        StyleButtonDef(index: 10, name: "Texto em balão",            value: Style(filled: true),                 writes: .filled,              reads: .filled),
        StyleButtonDef(index: 11, name: "Texto solto",               value: Style(filled: false),                writes: .filled,              reads: .filled),
        StyleButtonDef(index: 12, name: "Borrar em blocos",          value: Style(erase: false),                 writes: .erase,               reads: .erase),
        StyleButtonDef(index: 13, name: "Apagar com a média",        value: Style(erase: true),                  writes: .erase,               reads: .erase),
        StyleButtonDef(index: 14, name: "Lupa retangular",           value: Style(rounded: false),               writes: .rounded,             reads: .rounded),
        StyleButtonDef(index: 15, name: "Lupa redonda",              value: Style(rounded: true),                writes: .rounded,             reads: .rounded),
        StyleButtonDef(index: 16, name: "Com sombra",                value: Style(shadow: true),                 writes: .shadow,              reads: .shadow),
        StyleButtonDef(index: 17, name: "Sem sombra",                value: Style(shadow: false),                writes: .shadow,              reads: .shadow),
        StyleButtonDef(index: 18, name: "Preenchimento opaco",       value: Style(filled: true, opaque: true),   writes: [.filled, .opaque],   reads: [.filled, .opaque]),
        StyleButtonDef(index: 19, name: "Balão redondo",             value: Style(tip: .none),                   writes: .tip,                 reads: .tip),
        StyleButtonDef(index: 20, name: "Balão de ponta fina",       value: Style(tip: .thin),                   writes: .tip,                 reads: .tip),
        StyleButtonDef(index: 21, name: "Balão de ponta grossa",     value: Style(tip: .thick),                  writes: .tip,                 reads: .tip),
    ]

    public static func slots(for tool: Tool) -> [Int] {
        switch tool {
        case .rectangle:                    return [0, 1, 2, 3, 18]
        case .oval:                         return [2, 3, 18]
        case .line:                         return [4, 5]
        case .arrow:                        return [6, 7, 8, 9]
        case .text:                         return [10, 11]
        case .blur:                         return [12, 13]
        case .magnifier:                    return [14, 15]
        case .backdrop:                     return [0, 1, 16, 17]
        case .counter:                      return [19, 20, 21]
        case .freehand, .highlighter, .ruler, .select: return []
        }
    }
}

public struct Shape: Equatable, Hashable, Sendable {
    public var tool: Tool
    public var area: VRect
    public var color: VColor
    public var thickness: Int
    public var style: Style
    public var origin: Corner
    public var points: [VPoint]
    public var text: String

    public init(
        tool: Tool,
        area: VRect = VRect(),
        color: VColor = .red,
        thickness: Int = 3,
        style: Style = Style(),
        origin: Corner = .topLeft,
        points: [VPoint] = [],
        text: String = ""
    ) {
        self.tool = tool
        self.area = area
        self.color = color
        self.thickness = thickness
        self.style = style
        self.origin = origin
        self.points = points
        self.text = text
    }

    public func lineEnds() -> (from: VPoint, to: VPoint) {
        let l = area.x
        let t = area.y
        let r = area.right
        let b = area.bottom
        switch origin {
        case .topLeft:     return (VPoint(l, t), VPoint(r, b))
        case .topRight:    return (VPoint(r, t), VPoint(l, b))
        case .bottomRight: return (VPoint(r, b), VPoint(l, t))
        case .bottomLeft:  return (VPoint(l, b), VPoint(r, t))
        }
    }

    public var lensRect: VRect {
        guard points.count >= 2 else { return area }
        return VRect.from(p1: points[0], p2: points[1])
    }

    public mutating func setLensRect(_ rect: VRect) {
        points = [VPoint(rect.x, rect.y), VPoint(rect.right, rect.bottom)]
    }

    public func flipped(across: Bool, down: Bool) -> Shape {
        var copy = self
        copy.origin = origin.mirrored(across: across, down: down)
        if tool.isStrokeTool {
            copy.points = points.map { p in
                VPoint(
                    across ? (2 * area.x + area.width - p.x) : p.x,
                    down ? (2 * area.y + area.height - p.y) : p.y
                )
            }
        }
        return copy
    }

    public func moved(dx: Int, dy: Int) -> Shape {
        var copy = self
        copy.area = area.offset(dx: dx, dy: dy)
        if tool.isStrokeTool || tool == .counter {
            copy.points = points.map { VPoint($0.x + dx, $0.y + dy) }
        }
        return copy
    }
}

public struct Scene: Equatable, Sendable {
    public var crop: VRect
    public var shapes: [Shape]
    public var factor: Double

    public init(crop: VRect = VRect(), shapes: [Shape] = [], factor: Double = 1.0) {
        self.crop = crop
        self.shapes = shapes
        self.factor = factor
    }

    public var backdropIndex: Int? {
        shapes.firstIndex(where: { $0.tool == .backdrop })
    }

    public var backdrop: Shape? {
        backdropIndex.map { shapes[$0] }
    }

    public var margin: Int {
        guard let b = backdrop else { return 0 }
        return b.thickness * EditorConstants.backdropStep
    }

    public func counterNumber(at index: Int) -> Int {
        var count = 1
        let upper = min(index, shapes.count)
        for i in 0..<upper {
            if shapes[i].tool == .counter {
                count += 1
            }
        }
        return count
    }

    public var nextCounterNumber: Int {
        counterNumber(at: shapes.count)
    }
}

public enum Popover: Equatable, Sendable {
    case none
    case resize
    case zoom
    case rulerHelp
}

public enum Grab: Equatable, Sendable {
    case none
    case body
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
    case lineStart
    case lineEnd
    case tip

    public static let boxHandles: [Grab] = [
        .topLeft, .top, .topRight, .right, .bottomRight, .bottom, .bottomLeft, .left
    ]
}

public enum Probe: Equatable, Sendable {
    case none
    case vertical
    case horizontal
    case left
    case right
    case up
    case down
}

public enum WheelMode: String, CaseIterable, Equatable, Sendable {
    case plain = "roda"
    case ctrl = "ctrl+roda"
    case shift = "shift+roda"

    public var displayName: String {
        switch self {
        case .plain: return "Roda do mouse"
        case .ctrl:  return "Ctrl + roda"
        case .shift: return "Shift + roda"
        }
    }
}

public enum EditorConstants {
    public static let minThickness = 1
    public static let maxThickness = 12
    public static let cornerRadius = 12
    public static let fillAlpha: UInt8 = 64
    public static let highlightAlpha: UInt8 = 110
    public static let handleSize = 8
    public static let handleReach = 3
    public static let lineReach = 6
    public static let clickSlop = 3
    public static let cropMinDrag = 8
    public static let strokeStep = 3
    public static let guideReach = 5
    public static let blurGrain = 2
    public static let magnifierZoom = 3
    public static let magnifierGap = 10
    public static let backdropStep = 10
    public static let shadowLayers = 12
    public static let shadowAlpha: UInt8 = 16
    public static let shadowDrop = 4
    public static let rulerTolerance = 12
    public static let textScale = 4
    public static let textMinColumns = 10
    public static let tipHandleReach: Double = 2.2
    public static let toolbarHeight = 44
    public static let toolButtonSize = 34
    public static let toolButtonGap = 2
    public static let toolButtonTop = 5
    public static let toolbarMargin = 6
    public static let toolbarGroupGap = 14
    public static let iconSize = 24
    public static let minClientWidth = 1250
    public static let minCanvasHeight = 240
    public static let statusBlockWidth = 390
    public static let statusMessageGap = 20
    public static let statusMessageRoom = 170
    public static let optionsHeight = 44
    public static let optionsMargin = 8
    public static let optionsPadding = 12
    public static let swatchSize = 24
    public static let swatchGap = 12
    public static let sliderWidth = 190
    public static let styleButtonSize = 30
    public static let styleGap = 4
    public static let styleGroupGap = 14
    public static let chromeRadius = 8
    public static let buttonRadius = 6
    public static let paletteCell = 28
    public static let paletteGap = 6
    public static let palettePadding = 12
    public static let paletteDrop = 6
    public static let customGap = 8
    public static let customHeight = 26
    public static let paletteWidth = 24 + 4 * 28 + 3 * 6 // 154
    public static let paletteHeight = 24 + 2 * 28 + 6 + 8 + 26 // 120
    public static let resizeButtonWidth = 52
    public static let resizeButtonHeight = 30
    public static let resizeGap = 4
    public static let resizePadding = 12
    public static let resizeTitleHeight = 22
    public static let resizePanelWidth = 2 * 12 + 6 * 52 + 5 * 4 // 356
    public static let resizePanelHeight = 2 * 12 + 22 + 30 // 76
    public static let zoomStep = 1.25
    public static let maxDisplayScale = 8.0
    public static let focusFill = 0.8
    public static let zoomPanelWidth = 380
    public static let zoomButtonSize = 34
    public static let zoomLineHeight = 20
    public static let zoomPanelHeight = 3 * 12 + 34 + 4 * 20 // 150
    public static let rulerHelpWidth = 320
    public static let rulerHelpHeight = 88
    public static let pickerReach = 10
    public static let resizeFactors: [Double] = [0.25, 1.0 / 3.0, 0.5, 1.0, 2.0, 4.0]
    public static let resizeLabels: [String] = ["25%", "33%", "50%", "1×", "2×", "4×"]
}
