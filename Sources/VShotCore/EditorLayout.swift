import Foundation
import CoreGraphics
import AppKit

// MARK: - Toolbar, Panels & Popovers Exact Layout Geometry

public enum ToolbarAction: Int, CaseIterable, Sendable {
    case copy = 0
    case save = 1

    public var iconName: String {
        switch self {
        case .copy: return "copy"
        case .save: return "save"
        }
    }

    public var label: String {
        switch self {
        case .copy: return "Copiar e fechar"
        case .save: return "Salvar e fechar"
        }
    }
}

public enum EditorLayout {
    public static let actionCount = ToolbarAction.allCases.count
    public static let toolCount = Tool.allCases.count

    public static func actionRect(index: Int) -> VRect {
        let step = EditorConstants.toolButtonSize + EditorConstants.toolButtonGap
        let x = EditorConstants.toolbarMargin + index * step
        return VRect(x: x, y: EditorConstants.toolButtonTop, width: EditorConstants.toolButtonSize, height: EditorConstants.toolButtonSize)
    }

    public static var actionsEndX: Int {
        let last = actionRect(index: actionCount - 1)
        return last.right
    }

    public static var separator1X: Int {
        actionsEndX + EditorConstants.toolbarGroupGap
    }

    public static var toolsStartX: Int {
        actionsEndX + EditorConstants.toolbarGroupGap * 2
    }

    public static func toolRect(index: Int) -> VRect {
        let step = EditorConstants.toolButtonSize + EditorConstants.toolButtonGap
        let x = toolsStartX + index * step
        return VRect(x: x, y: EditorConstants.toolButtonTop, width: EditorConstants.toolButtonSize, height: EditorConstants.toolButtonSize)
    }

    public static var toolsEndX: Int {
        toolRect(index: toolCount - 1).right
    }

    public static var separator2X: Int {
        toolsEndX + EditorConstants.toolbarGroupGap
    }

    public static var snapButtonRect: VRect {
        let x = toolsEndX + EditorConstants.toolbarGroupGap * 2
        return VRect(x: x, y: EditorConstants.toolButtonTop, width: EditorConstants.toolButtonSize, height: EditorConstants.toolButtonSize)
    }

    public static var toolbarToolsWidth: Int {
        snapButtonRect.right + EditorConstants.toolbarMargin
    }

    // Right status blocks
    public static func hasRightBlocks(width: Int) -> Bool {
        width - EditorConstants.statusBlockWidth >= toolbarToolsWidth
    }

    public static func pickerBlockRect(width: Int) -> VRect {
        VRect(x: width - 390, y: 0, width: 170, height: EditorConstants.toolbarHeight)
    }

    public static func sizeBlockRect(width: Int) -> VRect {
        VRect(x: width - 210, y: 0, width: 120, height: EditorConstants.toolbarHeight)
    }

    public static func zoomBlockRect(width: Int) -> VRect {
        VRect(x: width - 80, y: 0, width: 70, height: EditorConstants.toolbarHeight)
    }

    public static func statusMessageRect(width: Int) -> VRect? {
        let rightLimit = hasRightBlocks(width: width) ? (width - EditorConstants.statusBlockWidth) : width
        let avail = rightLimit - toolbarToolsWidth
        guard avail >= EditorConstants.statusMessageRoom else { return nil }
        return VRect(
            x: toolbarToolsWidth,
            y: 0,
            width: avail - EditorConstants.statusMessageGap,
            height: EditorConstants.toolbarHeight
        )
    }

    // Hit tests on toolbar
    public static func actionAt(_ p: VPoint) -> ToolbarAction? {
        guard p.y < EditorConstants.toolbarHeight else { return nil }
        for action in ToolbarAction.allCases {
            if actionRect(index: action.rawValue).contains(p) { return action }
        }
        return nil
    }

    public static func toolAt(_ p: VPoint) -> Tool? {
        guard p.y < EditorConstants.toolbarHeight else { return nil }
        for tool in Tool.allCases {
            if toolRect(index: tool.rawValue).contains(p) { return tool }
        }
        return nil
    }

    // MARK: Options Panel

    public static func optionsWidth(for tool: Tool) -> Int {
        let swatchSpan = tool.hasSwatch ? (EditorConstants.swatchSize + EditorConstants.swatchGap) : 0
        let slots = StyleCatalog.slots(for: tool)
        let styleSpan = slots.isEmpty
            ? 0
            : (EditorConstants.styleGroupGap + slots.count * EditorConstants.styleButtonSize + max(0, slots.count - 1) * EditorConstants.styleGap)
        return EditorConstants.optionsPadding * 2 + swatchSpan + EditorConstants.sliderWidth + styleSpan
    }

    public static func optionsRect(for tool: Tool, canvasWidth: Int) -> VRect {
        let w = optionsWidth(for: tool)
        let x = max(EditorConstants.optionsMargin, canvasWidth - w - EditorConstants.optionsMargin)
        let y = EditorConstants.toolbarHeight + EditorConstants.optionsMargin
        return VRect(x: x, y: y, width: w, height: EditorConstants.optionsHeight)
    }

    public static func swatchRect(for tool: Tool, canvasWidth: Int) -> VRect? {
        guard tool.hasSwatch else { return nil }
        let panel = optionsRect(for: tool, canvasWidth: canvasWidth)
        return VRect(
            x: panel.x + EditorConstants.optionsPadding,
            y: panel.y + (panel.height - EditorConstants.swatchSize) / 2,
            width: EditorConstants.swatchSize,
            height: EditorConstants.swatchSize
        )
    }

    public static func sliderTrackRect(for tool: Tool, canvasWidth: Int) -> VRect {
        let panel = optionsRect(for: tool, canvasWidth: canvasWidth)
        let swatchSpan = tool.hasSwatch ? (EditorConstants.swatchSize + EditorConstants.swatchGap) : 0
        return VRect(
            x: panel.x + EditorConstants.optionsPadding + swatchSpan,
            y: panel.y,
            width: EditorConstants.sliderWidth,
            height: panel.height
        )
    }

    public static func knobCenterX(thickness: Int, track: VRect) -> Int {
        let t = min(max(thickness, EditorConstants.minThickness), EditorConstants.maxThickness)
        let ratio = Double(t - EditorConstants.minThickness) / Double(EditorConstants.maxThickness - EditorConstants.minThickness)
        return track.x + Int((8.0 + ratio * Double(track.width - 16)).rounded())
    }

    public static func thicknessAt(x: Int, track: VRect) -> Int {
        let usable = Double(track.width - 16)
        let ratio = Double(x - track.x - 8) / usable
        let raw = EditorConstants.minThickness + Int((ratio * Double(EditorConstants.maxThickness - EditorConstants.minThickness) + 0.5).rounded(.down))
        return min(max(raw, EditorConstants.minThickness), EditorConstants.maxThickness)
    }

    public static func styleButtonRects(for tool: Tool, canvasWidth: Int) -> [(slot: Int, rect: VRect)] {
        let slots = StyleCatalog.slots(for: tool)
        guard !slots.isEmpty else { return [] }
        let panel = optionsRect(for: tool, canvasWidth: canvasWidth)
        let groupW = slots.count * EditorConstants.styleButtonSize + (slots.count - 1) * EditorConstants.styleGap
        let startX = panel.right - EditorConstants.optionsPadding - groupW
        let y = panel.y + (panel.height - EditorConstants.styleButtonSize) / 2
        return slots.enumerated().map { (i, slot) in
            let rx = startX + i * (EditorConstants.styleButtonSize + EditorConstants.styleGap)
            return (slot, VRect(x: rx, y: y, width: EditorConstants.styleButtonSize, height: EditorConstants.styleButtonSize))
        }
    }

    // MARK: Color Palette Popover

    public static func paletteRect(for tool: Tool, canvasWidth: Int) -> VRect {
        let panel = optionsRect(for: tool, canvasWidth: canvasWidth)
        let swatch = swatchRect(for: tool, canvasWidth: canvasWidth) ?? VRect(x: panel.x + 12, y: panel.y + 10, width: 24, height: 24)
        let idealX = swatch.midX - EditorConstants.paletteWidth / 2
        let clampedX = min(max(idealX, EditorConstants.optionsMargin), max(EditorConstants.optionsMargin, canvasWidth - EditorConstants.paletteWidth - EditorConstants.optionsMargin))
        let y = panel.bottom + EditorConstants.paletteDrop
        return VRect(x: clampedX, y: y, width: EditorConstants.paletteWidth, height: EditorConstants.paletteHeight)
    }

    public static func paletteCellRect(index: Int, palette: VRect) -> VRect {
        let col = index % 4
        let row = index / 4
        let x = palette.x + EditorConstants.palettePadding + col * (EditorConstants.paletteCell + EditorConstants.paletteGap)
        let y = palette.y + EditorConstants.palettePadding + row * (EditorConstants.paletteCell + EditorConstants.paletteGap)
        return VRect(x: x, y: y, width: EditorConstants.paletteCell, height: EditorConstants.paletteCell)
    }

    public static func paletteCustomButtonRect(palette: VRect) -> VRect {
        let y = palette.y + EditorConstants.palettePadding + 2 * EditorConstants.paletteCell + EditorConstants.paletteGap + EditorConstants.customGap
        return VRect(
            x: palette.x + EditorConstants.palettePadding,
            y: y,
            width: palette.width - 2 * EditorConstants.palettePadding,
            height: EditorConstants.customHeight
        )
    }

    // MARK: Resize Popover

    public static func resizePanelRect(canvasWidth: Int) -> VRect {
        let block = sizeBlockRect(width: canvasWidth)
        let idealX = block.midX - EditorConstants.resizePanelWidth / 2
        let x = min(max(idealX, EditorConstants.optionsMargin), max(EditorConstants.optionsMargin, canvasWidth - EditorConstants.resizePanelWidth - EditorConstants.optionsMargin))
        return VRect(x: x, y: EditorConstants.toolbarHeight + EditorConstants.optionsMargin, width: EditorConstants.resizePanelWidth, height: EditorConstants.resizePanelHeight)
    }

    public static func resizeButtonRect(index: Int, panel: VRect) -> VRect {
        let x = panel.x + EditorConstants.resizePadding + index * (EditorConstants.resizeButtonWidth + EditorConstants.resizeGap)
        let y = panel.y + EditorConstants.resizePadding + EditorConstants.resizeTitleHeight
        return VRect(x: x, y: y, width: EditorConstants.resizeButtonWidth, height: EditorConstants.resizeButtonHeight)
    }

    // MARK: Zoom Popover

    public static func zoomPanelRect(canvasWidth: Int) -> VRect {
        let block = zoomBlockRect(width: canvasWidth)
        let idealX = block.midX - EditorConstants.zoomPanelWidth / 2
        let x = min(max(idealX, EditorConstants.optionsMargin), max(EditorConstants.optionsMargin, canvasWidth - EditorConstants.zoomPanelWidth - EditorConstants.optionsMargin))
        return VRect(x: x, y: EditorConstants.toolbarHeight + EditorConstants.optionsMargin, width: EditorConstants.zoomPanelWidth, height: EditorConstants.zoomPanelHeight)
    }

    public static func zoomMinusRect(panel: VRect) -> VRect {
        VRect(x: panel.x + EditorConstants.resizePadding, y: panel.y + EditorConstants.resizePadding, width: EditorConstants.zoomButtonSize, height: EditorConstants.zoomButtonSize)
    }

    public static func zoomPlusRect(panel: VRect) -> VRect {
        VRect(x: panel.right - EditorConstants.resizePadding - EditorConstants.zoomButtonSize, y: panel.y + EditorConstants.resizePadding, width: EditorConstants.zoomButtonSize, height: EditorConstants.zoomButtonSize)
    }

    // MARK: Ruler Help Popover

    public static func rulerHelpRect(canvasWidth: Int) -> VRect {
        let btn = toolRect(index: Tool.ruler.rawValue)
        let idealX = btn.midX - EditorConstants.rulerHelpWidth / 2
        let x = min(max(idealX, EditorConstants.optionsMargin), max(EditorConstants.optionsMargin, canvasWidth - EditorConstants.rulerHelpWidth - EditorConstants.optionsMargin))
        return VRect(x: x, y: EditorConstants.toolbarHeight + EditorConstants.optionsMargin, width: EditorConstants.rulerHelpWidth, height: EditorConstants.rulerHelpHeight)
    }
}

// MARK: - Window Opening Size & Scale Math

public enum ViewportMath {
    public static func fitWithin(imageW: Int, imageH: Int, limitW: Int, limitH: Int) -> Double {
        guard imageW > 0, imageH > 0, limitW > 0, limitH > 0 else { return 1.0 }
        let sx = Double(limitW) / Double(imageW)
        let sy = Double(limitH) / Double(imageH)
        return min(1.0, min(sx, sy))
    }

    public static func editorOpenSize(imageW: Int, imageH: Int, workAreaW: Int, workAreaH: Int, titleBarHeight: Int = 28) -> (clientWidth: Int, canvasHeight: Int) {
        let limitW = max(1, workAreaW)
        let limitH = max(1, workAreaH - titleBarHeight - EditorConstants.toolbarHeight)
        let scale = fitWithin(imageW: imageW, imageH: imageH, limitW: limitW, limitH: limitH)
        let cw = min(max(Int(Double(imageW) * scale), EditorConstants.minClientWidth), limitW)
        let ch = min(max(Int(Double(imageH) * scale), EditorConstants.minCanvasHeight), limitH)
        return (cw, ch)
    }

    public static func clampPan(pan: Int, viewSide: Int, canvasSide: Int) -> Int {
        if viewSide <= canvasSide { return 0 }
        let reach = (viewSide - canvasSide) / 2
        return min(max(pan, -reach), reach)
    }

    public static func zoomAfterResize(zoom: Double, oldScale: Double, newFitScale: Double) -> Double {
        if abs(zoom - 1.0) < 0.0001 { return 1.0 }
        guard newFitScale > 0 else { return 1.0 }
        let wanted = oldScale / newFitScale
        let maxZ = EditorConstants.maxDisplayScale / newFitScale
        return min(max(wanted, 1.0), max(1.0, maxZ))
    }
}
