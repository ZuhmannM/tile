// Zeichnet das App-Symbol und schreibt AppIcon.icns.
// Aufruf: swift scripts/symbol.swift Resources/AppIcon.icns
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let ziel = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let farbraum = CGColorSpace(name: CGColorSpace.sRGB)!

func farbe(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: farbraum, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255,
                                               CGFloat(hex & 0xFF) / 255, a])!
}

/// Zeichnet auf einer 1024er-Leinwand (y nach oben, Core Graphics).
func zeichne(_ c: CGContext) {
    // Grundform nach Apples Raster: 824 × 824, Rand 100, Eckenradius ~185.
    let form = CGRect(x: 100, y: 100, width: 824, height: 824)
    let pfad = CGPath(roundedRect: form, cornerWidth: 186, cornerHeight: 186, transform: nil)

    // Schatten unter der Form
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: farbe(0x000000, 0.28))
    c.addPath(pfad)
    c.setFillColor(farbe(0x3B5BDB))
    c.fillPath()
    c.restoreGState()

    // Verlauf: oben helles Blau, unten Violett
    c.saveGState()
    c.addPath(pfad)
    c.clip()
    let verlauf = CGGradient(colorsSpace: farbraum, colors: [farbe(0x5AA2FF), farbe(0x5B6CFF), farbe(0x7C4DFF)] as CFArray,
                             locations: [0, 0.5, 1])!
    c.drawLinearGradient(verlauf, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // Glanz oben
    let glanz = CGGradient(colorsSpace: farbraum, colors: [farbe(0xFFFFFF, 0.28), farbe(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(glanz, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])
    c.restoreGState()

    // Drei Kacheln: links volle Höhe, rechts zwei Viertel – randlos mit schmaler Fuge.
    let innen = form.insetBy(dx: 150, dy: 150)
    let fuge: CGFloat = 30
    let breite = (innen.width - fuge) / 2
    let hoehe = (innen.height - fuge) / 2
    let kacheln: [(CGRect, CGFloat)] = [
        (CGRect(x: innen.minX, y: innen.minY, width: breite, height: innen.height), 0.97),
        (CGRect(x: innen.minX + breite + fuge, y: innen.minY + hoehe + fuge, width: breite, height: hoehe), 0.78),
        (CGRect(x: innen.minX + breite + fuge, y: innen.minY, width: breite, height: hoehe), 0.52),
    ]
    for (r, deckkraft) in kacheln {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: farbe(0x1A1060, 0.30))
        c.addPath(CGPath(roundedRect: r, cornerWidth: 46, cornerHeight: 46, transform: nil))
        c.setFillColor(farbe(0xFFFFFF, deckkraft))
        c.fillPath()
        c.restoreGState()
    }
    // Titelleiste der linken Kachel: drei Punkte
    let links = kacheln[0].0
    for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
        let d: CGFloat = 26
        c.setFillColor(farbe(UInt32(hex), 0.95))
        c.fillEllipse(in: CGRect(x: links.minX + 34 + CGFloat(i) * 38, y: links.maxY - 34 - d, width: d, height: d))
    }
}

func bild(_ kante: Int) -> CGImage {
    let c = CGContext(data: nil, width: kante, height: kante, bitsPerComponent: 8, bytesPerRow: 0, space: farbraum,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.setShouldAntialias(true)
    c.scaleBy(x: CGFloat(kante) / 1024, y: CGFloat(kante) / 1024)
    zeichne(c)
    return c.makeImage()!
}

let ordner = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Tile.iconset")
try? FileManager.default.removeItem(at: ordner)
try! FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
for (name, kante) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                      ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let url = ordner.appendingPathComponent("icon_\(name).png")
    let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, bild(kante), nil)
    CGImageDestinationFinalize(d)
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", ordner.path, "-o", ziel]
try! p.run()
p.waitUntilExit()
print(p.terminationStatus == 0 ? "✓ \(ziel)" : "✗ iconutil fehlgeschlagen")
exit(p.terminationStatus)
