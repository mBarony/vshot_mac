import Foundation
import CoreGraphics

public enum ColorPicker {
    public static let quickColors: [VColor] = [
        VColor(hex: 0xFF0000),
        VColor(hex: 0xFF8000),
        VColor(hex: 0xFFD700),
        VColor(hex: 0x00C000),
        VColor(hex: 0x0080C0),
        VColor(hex: 0x8010E0),
        VColor(hex: 0x000000),
        VColor(hex: 0xFFFFFF)
    ]

    public static let formatNames: [String] = [
        "#HEX",
        "HEX",
        "CSS",
        "RGB",
        "Android",
        "UIColor",
        "C#",
        "OKLCH"
    ]

    public static func format(_ color: VColor, index: Int) -> String {
        let r = Int(color.r)
        let g = Int(color.g)
        let b = Int(color.b)
        switch index % formatNames.count {
        case 0:
            return String(format: "#%02X%02X%02X", r, g, b)
        case 1:
            return String(format: "%02X%02X%02X", r, g, b)
        case 2:
            return "rgba(\(r), \(g), \(b), 1)"
        case 3:
            return String(format: "(%.2f, %.2f, %.2f)", Double(r) / 255.0, Double(g) / 255.0, Double(b) / 255.0)
        case 4:
            return String(format: "0xFF%02X%02X%02X", r, g, b)
        case 5:
            return String(format: "UIColor(red: %.2f, green: %.2f, blue: %.2f, alpha: 1.00)", Double(r) / 255.0, Double(g) / 255.0, Double(b) / 255.0)
        case 6:
            return "Color.FromArgb(255, \(r), \(g), \(b))"
        case 7:
            let (l, c, h) = toOKLCH(color)
            return String(format: "oklch(%.3f %.3f %.1f)", l, c, h)
        default:
            return String(format: "#%02X%02X%02X", r, g, b)
        }
    }

    public static func toOKLCH(_ color: VColor) -> (Double, Double, Double) {
        func linearize(_ v: UInt8) -> Double {
            let c = Double(v) / 255.0
            return c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(color.r)
        let g = linearize(color.g)
        let b = linearize(color.b)

        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)

        let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bLab = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s

        let C = sqrt(a * a + bLab * bLab)
        var H = atan2(bLab, a) * 180.0 / .pi
        if H < 0 { H += 360.0 }
        if C < 0.0005 { H = 0.0 }
        return (L, C, H)
    }

    public static func luminance(_ color: VColor) -> Int {
        299 * Int(color.r) + 587 * Int(color.g) + 114 * Int(color.b)
    }
}

// MARK: - Fast Top-Down RGBA Pixel Buffer (for eyedropper, ruler probe, tests)

public final class PixelSurface: @unchecked Sendable {
    public let width: Int
    public let height: Int
    public let bytesPerRow: Int
    public let pixels: UnsafeMutablePointer<UInt8> // RGBA8 premultiplied or straight (4 bytes/pixel)
    public let cgImage: CGImage

    public init?(image: CGImage) {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0 else { return nil }
        self.width = w
        self.height = h
        self.bytesPerRow = w * 4
        let byteCount = h * bytesPerRow
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: byteCount)
        buf.initialize(repeating: 0, count: byteCount)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            buf.deallocate()
            return nil
        }

        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let rendered = ctx.makeImage() else {
            buf.deallocate()
            return nil
        }
        self.pixels = buf
        self.cgImage = rendered
    }

    deinit {
        pixels.deallocate()
    }

    public func pixel(at x: Int, _ y: Int) -> VColor? {
        guard x >= 0, x < width, y >= 0, y < height else { return nil }
        let idx = y * bytesPerRow + x * 4
        return VColor(r: pixels[idx], g: pixels[idx + 1], b: pixels[idx + 2])
    }

    public func darkestPixel(around x: Int, _ y: Int, reach: Int) -> VColor? {
        guard width > 0, height > 0 else { return nil }
        let x0 = max(0, x - reach)
        let x1 = min(width - 1, x + reach)
        let y0 = max(0, y - reach)
        let y1 = min(height - 1, y + reach)
        guard x0 <= x1, y0 <= y1 else { return nil }

        var best = VColor(r: 255, g: 255, b: 255)
        var bestLum = Int.max
        for py in y0...y1 {
            let row = py * bytesPerRow
            for px in x0...x1 {
                let idx = row + px * 4
                let r = pixels[idx]
                let g = pixels[idx + 1]
                let b = pixels[idx + 2]
                let lum = 299 * Int(r) + 587 * Int(g) + 114 * Int(b)
                if lum < bestLum {
                    bestLum = lum
                    best = VColor(r: r, g: g, b: b)
                }
            }
        }
        return best
    }
}
