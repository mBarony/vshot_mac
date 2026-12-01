import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public struct StorageError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum Storage {
    /// Creates the target directory and any missing parent directories safely.
    public static func ensureDir(_ dir: URL) throws {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) {
            if isDir.boolValue { return }
            throw StorageError("o caminho existe e não é uma pasta")
        }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            throw StorageError("não foi possível criar a pasta: \(error.localizedDescription)")
        }
    }

    /// Generates `captura_YYYY-MM-DD_HH-mm-ss.png` (or `_1.png`, `_2.png`, ... on collision).
    public static func freePath(in dir: URL, now: Date = Date()) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = formatter.string(from: now)

        let base = "captura_\(stamp)"
        let primary = dir.appendingPathComponent("\(base).png")
        if !FileManager.default.fileExists(atPath: primary.path) {
            return primary
        }
        var suffix = 1
        while true {
            let candidate = dir.appendingPathComponent("\(base)_\(suffix).png")
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            suffix += 1
        }
    }

    /// Encodes `image` to PNG in memory and writes atomically with exact byte-count verification.
    public static func savePNG(_ image: CGImage, to directory: URL, now: Date = Date()) throws -> URL {
        try ensureDir(directory)
        let target = freePath(in: directory, now: now)
        try writePNG(image, toFile: target)
        return target
    }

    public static func writePNG(_ image: CGImage, toFile url: URL) throws {
        guard let data = encodePNG(image) else {
            throw StorageError("falha ao montar o PNG")
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw StorageError("falha ao gravar o PNG: \(error.localizedDescription)")
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.intValue ?? -1
        if fileSize != data.count {
            try? FileManager.default.removeItem(at: url)
            throw StorageError("falha ao gravar o PNG")
        }
    }

    public static func encodePNG(_ image: CGImage) -> Data? {
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            return nil
        }
        return mutableData as Data
    }
}
