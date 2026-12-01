import Foundation
import AppKit
import CoreGraphics
import VShotCore

enum Clipboard {
    static func copyImage(_ image: CGImage) -> Bool {
        guard let pngData = Storage.encodePNG(image) else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        let okPNG = pb.setData(pngData, forType: .png)
        // Also provide TIFF representation for apps that prefer TIFF on macOS
        let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        if let tiff = nsImage.tiffRepresentation {
            pb.setData(tiff, forType: .tiff)
        }
        return okPNG
    }

    static func copyText(_ text: String) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.setString(text, forType: .string)
    }
}
