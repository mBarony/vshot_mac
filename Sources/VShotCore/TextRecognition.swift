import Foundation
import CoreGraphics
import Vision

// MARK: - Text & QR Code Recognition (Apple Vision Framework)

public struct RecognitionError: Error, LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum TextRecognition {
    public static let previewLimit = 120

    /// Priority 1: QR Code (including horizontally flipped retry). Priority 2: OCR with line breaks preserved.
    public static func recognize(image: CGImage) throws -> String {
        if let qr = detectQR(in: image), !qr.isEmpty {
            return qr
        }
        return try recognizeText(in: image)
    }

    public static func detectQR(in image: CGImage) -> String? {
        if let direct = runQR(on: image) {
            return direct
        }
        // Mirrored QR fallback (matching VShot's quirc_flip fallback)
        if let flipped = flipHorizontally(image), let mirrored = runQR(on: flipped) {
            return mirrored
        }
        return nil
    }

    private static func runQR(on image: CGImage) -> String? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observations = request.results else { return nil }
        for obs in observations {
            if let payload = obs.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !payload.isEmpty {
                return payload
            }
        }
        return nil
    }

    private static func flipHorizontally(_ image: CGImage) -> CGImage? {
        guard let ctx = Renderer.makeContext(width: image.width, height: image.height) else { return nil }
        ctx.translateBy(x: CGFloat(image.width), y: 0)
        ctx.scaleBy(x: -1, y: 1)
        Renderer.drawImageTopDown(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height), ctx: ctx, interpolation: .none)
        return ctx.makeImage()
    }

    public static func recognizeText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = ["pt-BR", "pt-PT", "en-US", "es-ES"]

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw RecognitionError("erro no OCR do macOS: \(error.localizedDescription)")
        }

        guard let observations = request.results, !observations.isEmpty else {
            return ""
        }

        // Vision boundingBox uses bottom-left origin (larger maxY = higher on screen).
        // Sort top-to-bottom, grouping observations on roughly the same visual line left-to-right.
        struct TextBlock {
            let text: String
            let minX: CGFloat
            let midY: CGFloat
            let height: CGFloat
        }

        let blocks: [TextBlock] = observations.compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            let trimmed = top.string.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            let box = obs.boundingBox
            return TextBlock(text: trimmed, minX: box.minX, midY: box.midY, height: box.height)
        }
        guard !blocks.isEmpty else { return "" }

        // Sort top-to-bottom first
        let sortedByY = blocks.sorted { $0.midY > $1.midY }
        var lines: [[TextBlock]] = []

        for block in sortedByY {
            if let lastIdx = lines.indices.last {
                let ref = lines[lastIdx][0]
                let tolerance = max(min(ref.height, block.height) * 0.55, 0.01)
                if abs(block.midY - ref.midY) <= tolerance {
                    lines[lastIdx].append(block)
                    continue
                }
            }
            lines.append([block])
        }

        let joinedLines: [String] = lines.map { line in
            line.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: " ")
        }
        return joinedLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Joins multi-line recognized text into a single line (drops empty lines, trims each, joins with space).
    public static func joinedLines(_ text: String) -> String {
        text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Truncates to `limit` Unicode scalars (default 120) with trailing ellipsis `…`.
    public static func shortened(_ text: String, limit: Int = previewLimit) -> String {
        let single = text.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        let scalars = Array(single.unicodeScalars)
        if scalars.count <= limit {
            return single
        }
        return String(String.UnicodeScalarView(scalars.prefix(limit))) + "…"
    }
}
