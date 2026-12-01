import Foundation
import AppKit
import CoreGraphics
import ScreenCaptureKit
import VShotCore

// MARK: - Frozen Screen Snapshot & Multi-Display Capture (ScreenCaptureKit)

struct FrozenDisplay {
    let displayID: CGDirectDisplayID
    let framePoints: CGRect       // AppKit global coordinates (points, bottom-left origin)
    let cgFramePoints: CGRect     // CoreGraphics display bounds (points, top-left origin)
    let backingScale: CGFloat     // 1.0 or 2.0 (Retina)
    let image: CGImage            // Native physical pixel resolution
}

struct FrozenCapture {
    let displays: [FrozenDisplay]
    let compositeImage: CGImage   // Full captured image in physical pixels (top-left origin)
    let virtualFramePoints: CGRect // AppKit union frame of captured displays
    let virtualCGFramePoints: CGRect // CG union frame of captured displays (top-left origin)
    let compositeScale: CGFloat   // Pixels per point in compositeImage

    /// Converts a selection rect in AppKit global points into physical pixels inside `compositeImage`.
    func crop(appKitRect: CGRect) -> CGImage? {
        // Convert AppKit bottom-left global rect into top-down offset relative to virtualFramePoints
        let relX = appKitRect.minX - virtualFramePoints.minX
        let relY = virtualFramePoints.maxY - appKitRect.maxY
        let px = Int((relX * compositeScale).rounded())
        let py = Int((relY * compositeScale).rounded())
        let pw = Int((appKitRect.width * compositeScale).rounded())
        let ph = Int((appKitRect.height * compositeScale).rounded())
        let rect = VRect(x: px, y: py, width: pw, height: ph)
        return Renderer.cropImage(compositeImage, to: rect)
    }
}

struct CaptureError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum MonitorUtils {
    static func screenContainingCursor() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            if screen.frame.contains(mouse) {
                return screen
            }
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }
}

enum CaptureEngine {
    static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    /// Captures either all displays or only the display containing the cursor using ScreenCaptureKit.
    static func freeze(allMonitors: Bool, completion: @escaping (Result<FrozenCapture, Error>) -> Void) {
        if !hasPermission() {
            requestPermission()
            completion(.failure(CaptureError("Permita a Gravação de Tela para o VShot em Ajustes do Sistema → Privacidade e Segurança → Gravação de Tela")))
            return
        }

        let targetDisplayID: CGDirectDisplayID? = allMonitors ? nil : MonitorUtils.displayID(for: MonitorUtils.screenContainingCursor())
        let screensSnapshot = NSScreen.screens

        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let chosenDisplays: [SCDisplay]
                if let targetID = targetDisplayID, let match = content.displays.first(where: { $0.displayID == targetID }) {
                    chosenDisplays = [match]
                } else {
                    chosenDisplays = content.displays
                }

                guard !chosenDisplays.isEmpty else {
                    throw CaptureError("nenhum monitor encontrado")
                }

                var captured: [FrozenDisplay] = []
                captured.reserveCapacity(chosenDisplays.count)

                for scDisp in chosenDisplays {
                    let screen = screensSnapshot.first { MonitorUtils.displayID(for: $0) == scDisp.displayID }
                    let scale = screen?.backingScaleFactor ?? 2.0
                    let appKitFrame = screen?.frame ?? scDisp.frame
                    let cgBounds = CGDisplayBounds(scDisp.displayID)

                    let filter = SCContentFilter(display: scDisp, excludingWindows: [])
                    let cfg = SCStreamConfiguration()
                    cfg.width = Int((cgBounds.width * scale).rounded())
                    cfg.height = Int((cgBounds.height * scale).rounded())
                    cfg.scalesToFit = false
                    cfg.showsCursor = false
                    cfg.captureResolution = .best

                    let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                    captured.append(FrozenDisplay(
                        displayID: scDisp.displayID,
                        framePoints: appKitFrame,
                        cgFramePoints: cgBounds,
                        backingScale: scale,
                        image: cgImage
                    ))
                }

                let frozen = try compose(displays: captured)
                await MainActor.run {
                    completion(.success(frozen))
                }
            } catch {
                await MainActor.run {
                    if let ce = error as? CaptureError {
                        completion(.failure(ce))
                    } else {
                        completion(.failure(CaptureError(error.localizedDescription)))
                    }
                }
            }
        }
    }

    private static func compose(displays: [FrozenDisplay]) throws -> FrozenCapture {
        guard let first = displays.first else {
            throw CaptureError("nenhum monitor capturado")
        }

        // Fast zero-copy path for single display
        if displays.count == 1 {
            let d = first
            let actualScale = CGFloat(d.image.width) / max(d.framePoints.width, 1.0)
            return FrozenCapture(
                displays: displays,
                compositeImage: d.image,
                virtualFramePoints: d.framePoints,
                virtualCGFramePoints: d.cgFramePoints,
                compositeScale: actualScale
            )
        }

        // Multi-display virtual screen composite at max backing scale
        var unionAppKit = first.framePoints
        var unionCG = first.cgFramePoints
        var maxScale = first.backingScale
        for d in displays.dropFirst() {
            unionAppKit = unionAppKit.union(d.framePoints)
            unionCG = unionCG.union(d.cgFramePoints)
            maxScale = max(maxScale, d.backingScale)
        }

        let compW = max(Int((unionAppKit.width * maxScale).rounded()), 1)
        let compH = max(Int((unionAppKit.height * maxScale).rounded()), 1)
        guard let ctx = Renderer.makeContext(width: compW, height: compH) else {
            throw CaptureError("falha ao montar a imagem da tela virtual")
        }
        ctx.setFillColor(VColor.black.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: compW, height: compH))

        for d in displays {
            let rx = (d.framePoints.minX - unionAppKit.minX) * maxScale
            let ry = (unionAppKit.maxY - d.framePoints.maxY) * maxScale
            let rw = d.framePoints.width * maxScale
            let rh = d.framePoints.height * maxScale
            Renderer.drawImageTopDown(d.image, in: CGRect(x: rx, y: ry, width: rw, height: rh), ctx: ctx, interpolation: .high)
        }

        guard let composite = ctx.makeImage() else {
            throw CaptureError("falha ao finalizar a composição dos monitores")
        }

        return FrozenCapture(
            displays: displays,
            compositeImage: composite,
            virtualFramePoints: unionAppKit,
            virtualCGFramePoints: unionCG,
            compositeScale: maxScale
        )
    }
}
