// Generates Resources/AppIcon.icns. Run: swift Scripts/make-icon.swift
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Draws in a 1024×1024 coordinate space (origin bottom-left), following the macOS icon grid.
func drawIcon(_ ctx: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.4))
    ctx.addPath(bodyPath)
    ctx.setFillColor(color(0x1A1D24))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(0x323846), color(0x111318)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    let amplitudes: [CGFloat] = [0.16, 0.28, 0.44, 0.34, 0.58, 0.78, 0.52, 0.40, 0.70, 0.95, 0.82, 0.62, 0.90,
                                 1.0, 0.74, 0.55, 0.86, 0.68, 0.44, 0.60, 0.36, 0.48, 0.28, 0.20, 0.14]
    let firstX: CGFloat = 196, lastX: CGFloat = 828
    let spacing = (lastX - firstX) / CGFloat(amplitudes.count - 1)
    // Markers sit midway between bars 7/8 and 17/18.
    let inX = firstX + spacing * 7.5, outX = firstX + spacing * 17.5
    ctx.setFillColor(color(0x34C759, 0.26))
    ctx.fill(CGRect(x: inX, y: 100, width: outX - inX, height: 824))

    // Center line
    ctx.setFillColor(color(0xFFFFFF, 0.10))
    ctx.fill(CGRect(x: 150, y: 510, width: 724, height: 4))

    ctx.setLineCap(.round)
    ctx.setLineWidth(13)
    for (i, amplitude) in amplitudes.enumerated() {
        let x = firstX + CGFloat(i) * spacing
        let inside = x > inX && x < outX
        ctx.setStrokeColor(inside ? color(0xA8DCFF) : color(0x5FA8FF, 0.6))
        let half = max(10, amplitude * 250)
        ctx.move(to: CGPoint(x: x, y: 512 - half))
        ctx.addLine(to: CGPoint(x: x, y: 512 + half))
        ctx.strokePath()
    }

    func marker(at x: CGFloat, hex: UInt32, flagRight: Bool) {
        ctx.setFillColor(color(hex))
        ctx.fill(CGRect(x: x - 4, y: 150, width: 8, height: 640))
        let flag = CGRect(x: flagRight ? x - 4 : x - 72, y: 760, width: 76, height: 76)
        ctx.addPath(CGPath(roundedRect: flag, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.fillPath()
    }
    marker(at: inX, hex: 0x34C759, flagRight: true)
    marker(at: outX, hex: 0xFF453A, flagRight: false)
    ctx.restoreGState()

    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 184, cornerHeight: 184, transform: nil))
    ctx.setStrokeColor(color(0xFFFFFF, 0.10))
    ctx.setLineWidth(3)
    ctx.strokePath()
}

func writePNG(size: Int, to url: URL) {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    drawIcon(ctx)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    writePNG(size: base, to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(size: base * 2, to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
writePNG(size: 1024, to: root.appendingPathComponent("Resources/AppIcon-preview.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
