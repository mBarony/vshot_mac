#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT/AppBundle/Info.plist")"
APP_PATH="$ROOT/build/VShot.app"
DMG_NAME="VShot-${VERSION}-macOS.dmg"
DMG_FINAL="$ROOT/build/${DMG_NAME}"
DMG_RW="/tmp/VShot-${VERSION}-rw.dmg"
STAGE="/tmp/vshot-dmg-stage"
VOL_NAME="VShot ${VERSION}"

# Window logical dimensions (matches Finder bounds exactly — zero white margins!)
WIN_W=640
WIN_H=400

# 1. Build fresh release VShot.app (unless --skip-build is passed)
if [[ "${1:-}" != "--skip-build" ]]; then
    "$ROOT/scripts/build-app.sh"
fi

# 2. Prepare staging directory with VShot.app + Applications symlink + Retina background
rm -rf "$STAGE" "$DMG_RW" "$DMG_FINAL"
mkdir -p "$STAGE/.background"
cp -R "$APP_PATH" "$STAGE/VShot.app"
ln -s /Applications "$STAGE/Applications"

# Generate crisp 640x400 @2x (1280x800, 144 DPI) light macOS installer background
# Note: macOS Finder always draws icon labels in black on custom DMG backgrounds,
# so a clean light gradient gives maximum legibility and native Apple polish.
CLANG_CACHE="${CLANG_MODULE_CACHE_PATH:-/tmp/vshot-clang-cache}"
swift -module-cache-path "$CLANG_CACHE" -e '
import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let ptW: CGFloat = 640
let ptH: CGFloat = 400
let pxW = Int(ptW * 2)
let pxH = Int(ptH * 2)

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil,
    width: pxW,
    height: pxH,
    bitsPerComponent: 8,
    bytesPerRow: pxW * 4,
    space: cs,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
ctx.translateBy(x: 0, y: CGFloat(pxH))
ctx.scaleBy(x: 2, y: -2) // Logical 640x400 @2x

// Soft modern light macOS gradient (#FAFAFC -> #EAEAF0)
let bgColors = [
    CGColor(srgbRed: 0.980, green: 0.980, blue: 0.988, alpha: 1.0),
    CGColor(srgbRed: 0.918, green: 0.922, blue: 0.941, alpha: 1.0)
] as CFArray
let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 1.0])!
ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: ptH), options: [])

// Subtle warm orange top accent bar
let accentColors = [
    CGColor(srgbRed: 0.92, green: 0.44, blue: 0.20, alpha: 1.0),
    CGColor(srgbRed: 0.78, green: 0.27, blue: 0.08, alpha: 1.0)
] as CFArray
let accentGrad = CGGradient(colorsSpace: cs, colors: accentColors, locations: [0.0, 1.0])!
ctx.saveGState()
ctx.clip(to: CGRect(x: 0, y: 0, width: ptW, height: 4))
ctx.drawLinearGradient(accentGrad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: ptW, y: 0), options: [])
ctx.restoreGState()

// Soft elevated card framing the drag-and-drop area
let cardRect = CGRect(x: 56, y: 112, width: ptW - 112, height: 222)
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
ctx.saveGState()
ctx.setFillColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.78))
ctx.addPath(cardPath)
ctx.fillPath()
ctx.setStrokeColor(CGColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.08))
ctx.setLineWidth(1.0)
ctx.addPath(cardPath)
ctx.strokePath()
ctx.restoreGState()

// Crisp orange arrow between VShot.app (x=185, y=212) and Applications (x=455, y=212)
ctx.saveGState()
let ay: CGFloat = 210
ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.36, blue: 0.14, alpha: 0.95))
ctx.setLineWidth(3.5)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: 280, y: ay))
ctx.addLine(to: CGPoint(x: 356, y: ay))
ctx.move(to: CGPoint(x: 342, y: ay - 13))
ctx.addLine(to: CGPoint(x: 357, y: ay))
ctx.addLine(to: CGPoint(x: 342, y: ay + 13))
ctx.strokePath()
ctx.restoreGState()

// Title & subtitle with high contrast dark charcoal typography
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

let centerPara = NSMutableParagraphStyle()
centerPara.alignment = .center

let title = NSAttributedString(string: "VShot", attributes: [
    .font: NSFont.systemFont(ofSize: 24, weight: .bold),
    .foregroundColor: NSColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1.0),
    .paragraphStyle: centerPara
])
title.draw(in: CGRect(x: 0, y: 30, width: ptW, height: 32))

let subtitle = NSAttributedString(string: "Arraste o VShot para a pasta Aplicativos para instalar", attributes: [
    .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
    .foregroundColor: NSColor(srgbRed: 0.36, green: 0.37, blue: 0.41, alpha: 1.0),
    .paragraphStyle: centerPara
])
subtitle.draw(in: CGRect(x: 0, y: 64, width: ptW, height: 22))

let footer = NSAttributedString(string: "macOS 14+ · Nativo em Swift", attributes: [
    .font: NSFont.systemFont(ofSize: 11, weight: .regular),
    .foregroundColor: NSColor(srgbRed: 0.52, green: 0.53, blue: 0.57, alpha: 1.0),
    .paragraphStyle: centerPara
])
footer.draw(in: CGRect(x: 0, y: 356, width: ptW, height: 18))

NSGraphicsContext.restoreGraphicsState()

let img = ctx.makeImage()!
let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, [kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144] as CFDictionary)
CGImageDestinationFinalize(dest)
' "$STAGE/.background/dmg-bg.png"

# 3. Create writable HFS+ DMG
echo "Montando imagem DMG..."
hdiutil create \
    -srcfolder "$STAGE" \
    -volname "$VOL_NAME" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -size 32m \
    "$DMG_RW" >/dev/null

# 4. Mount & customize Finder window bounds, icon positions, volume icon, and clean chrome
MOUNT_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$DMG_RW")"
DEV_NAME="$(echo "$MOUNT_OUT" | awk '/\/Volumes\// {print $1; exit}')"
MOUNT_DIR="$(echo "$MOUNT_OUT" | sed -n 's/.*\(\/Volumes\/.*\)/\1/p' | head -n 1)"

if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
    MOUNT_BASENAME="$(basename "$MOUNT_DIR")"
    # Set volume icon cleanly using AppKit (no deprecated SetFile needed)
    swift -module-cache-path "$CLANG_CACHE" -e '
    import AppKit
    if let img = NSImage(contentsOfFile: CommandLine.arguments[1]) {
        NSWorkspace.shared.setIcon(img, forFile: CommandLine.arguments[2], options: [])
    }
    ' "$ROOT/AppBundle/AppIcon.icns" "$MOUNT_DIR" 2>/dev/null || true

    # Note: Finder window bounds include the ~28px titlebar, so total outer height = WIN_H + 28 = 428
    osascript <<EOF
tell application "Finder"
    tell disk "$MOUNT_BASENAME"
        open
        delay 0.5
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set pathbar visible of container window to false
        set sidebar width of container window to 0
        set the bounds of container window to {220, 140, 860, 568}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 108
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:dmg-bg.png"
        set position of item "VShot.app" of container window to {185, 210}
        set position of item "Applications" of container window to {455, 210}
        update without registering applications
        delay 1.5
        close
    end tell
end tell
EOF
    sync
    hdiutil detach "$DEV_NAME" -quiet || hdiutil detach "$DEV_NAME" -force -quiet
fi

# 5. Convert to compressed read-only UDZO DMG
echo "Comprimindo $DMG_NAME..."
hdiutil convert "$DMG_RW" -format UDZO -imagekey zlib-level=9 -o "$DMG_FINAL" >/dev/null
rm -rf "$STAGE" "$DMG_RW"

DMG_SIZE="$(du -h "$DMG_FINAL" | awk '{print $1}')"
echo "Pronto: $DMG_FINAL ($DMG_SIZE)"
