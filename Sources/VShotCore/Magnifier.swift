import Foundation

// MARK: - Magnifier Lens Initial Placement

public enum MagnifierMath {
    public static func direction(for origin: Corner) -> (across: Int, down: Int) {
        switch origin {
        case .topLeft:     return (-1, -1)
        case .topRight:    return (1, -1)
        case .bottomRight: return (1, 1)
        case .bottomLeft:  return (-1, 1)
        }
    }

    public static func lensToward(area: VRect, across: Int, down: Int) -> VRect {
        let w = area.width * EditorConstants.magnifierZoom
        let h = area.height * EditorConstants.magnifierZoom
        let x = area.x + (area.width - w) / 2 + across * ((area.width + w) / 2 + EditorConstants.magnifierGap)
        let y = area.y + (area.height - h) / 2 + down * ((area.height + h) / 2 + EditorConstants.magnifierGap)
        return VRect(x: x, y: y, width: w, height: h)
    }

    public static func lensWithin(area: VRect, origin: Corner, crop: VRect) -> VRect {
        var (across, down) = direction(for: origin)
        let first = lensToward(area: area, across: across, down: down)
        if first.x < crop.x || first.right > crop.right {
            across = -across
        }
        if first.y < crop.y || first.bottom > crop.bottom {
            down = -down
        }
        var lens = lensToward(area: area, across: across, down: down)
        let maxX = max(crop.x, crop.right - lens.width)
        let maxY = max(crop.y, crop.bottom - lens.height)
        lens.x = min(max(lens.x, crop.x), maxX)
        lens.y = min(max(lens.y, crop.y), maxY)
        return lens
    }
}
