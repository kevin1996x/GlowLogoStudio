// GlowLogoStudio icon artwork, based on the upstream MIT icon generator's canvas/layout.
// The original glowing L and sparkle identify GlowLogoStudio without using Apple's logo as its icon.
// Run from the repository root: swift scripts/make-icon.swift [preview.png]
import AppKit
import SwiftUI

let canvas = 1024.0
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius = 185.4
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func drawIcon(in context: CGContext) {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: body).cgPath
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0, 0, 0, 0.4))
    context.addPath(shape)
    context.setFillColor(rgb(0.045, 0.068, 0.095))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    let base = CGGradient(colorsSpace: colorSpace, colors: [
        rgb(0.22, 0.27, 0.34), rgb(0.105, 0.14, 0.20), rgb(0.038, 0.052, 0.085)
    ] as CFArray, locations: [0, 0.52, 1])!
    context.drawLinearGradient(base, start: CGPoint(x: 160, y: 920), end: CGPoint(x: 850, y: 105), options: [])

    // A subdued cyan-blue illumination behind the mark, visible against graphite at small sizes.
    let center = CGPoint(x: 512, y: 520)
    let ambient = CGGradient(colorsSpace: colorSpace, colors: [
        rgb(0.24, 0.60, 0.96, 0.28), rgb(0.14, 0.38, 0.70, 0.16), rgb(0.10, 0.30, 0.60, 0)
    ] as CFArray, locations: [0, 0.40, 1])!
    context.drawRadialGradient(ambient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 410, options: [])

    // A fine inset outline evokes a laptop lid, rather than an imitation of an official Apple mark.
    let lid = RoundedRectangle(cornerRadius: 82, style: .continuous).path(in: CGRect(x: 225, y: 284, width: 574, height: 463)).cgPath
    context.addPath(lid)
    context.setStrokeColor(rgb(0.60, 0.76, 0.92, 0.20))
    context.setLineWidth(12)
    context.strokePath()
    let mark = CGMutablePath()
    mark.move(to: CGPoint(x: 425, y: 642))
    mark.addLine(to: CGPoint(x: 425, y: 438))
    mark.addQuadCurve(to: CGPoint(x: 451, y: 412), control: CGPoint(x: 425, y: 412))
    mark.addLine(to: CGPoint(x: 604, y: 412))

    // Bright rounded monogram: layered bloom and a crisp white-to-cyan light bar.
    context.saveGState()
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setShadow(offset: .zero, blur: 68, color: rgb(0.25, 0.72, 1, 0.94))
    context.addPath(mark)
    context.setLineWidth(88)
    context.setStrokeColor(rgb(0.49, 0.82, 1))
    context.strokePath()
    context.restoreGState()
    context.saveGState()
    context.addPath(mark)
    context.setLineWidth(77)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.replacePathWithStrokedPath()
    context.clip()
    let light = CGGradient(colorsSpace: colorSpace, colors: [
        rgb(0.99, 1, 1), rgb(0.79, 0.95, 1), rgb(0.41, 0.79, 1)
    ] as CFArray, locations: [0, 0.50, 1])!
    context.drawLinearGradient(light, start: CGPoint(x: 390, y: 665), end: CGPoint(x: 635, y: 390),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    // A small, angular point of light completes the L without mimicking an Apple logo.
    let gleam = CGMutablePath()
    gleam.move(to: CGPoint(x: 625, y: 681))
    gleam.addQuadCurve(to: CGPoint(x: 681, y: 625), control: CGPoint(x: 638, y: 638))
    gleam.addQuadCurve(to: CGPoint(x: 625, y: 569), control: CGPoint(x: 638, y: 612))
    gleam.addQuadCurve(to: CGPoint(x: 569, y: 625), control: CGPoint(x: 612, y: 612))
    gleam.addQuadCurve(to: CGPoint(x: 625, y: 681), control: CGPoint(x: 612, y: 638))
    gleam.closeSubpath()
    context.saveGState()
    context.setShadow(offset: .zero, blur: 36, color: rgb(0.30, 0.77, 1, 0.9))
    context.addPath(gleam)
    context.setFillColor(rgb(0.87, 0.98, 1))
    context.fillPath()
    context.restoreGState()

    context.restoreGState()
    context.addPath(shape)
    context.setStrokeColor(rgb(0.85, 0.92, 1, 0.17))
    context.setLineWidth(3)
    context.strokePath()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    let context = graphics.cgContext
    context.scaleBy(x: Double(size) / canvas, y: Double(size) / canvas)
    drawIcon(in: context)
    graphics.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("GlowLogoStudio-icon-\(UUID().uuidString)")
let iconset = tempDir.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }
for points in [16, 32, 128, 256, 512] {
    try png(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let generated = tempDir.appendingPathComponent("AppIcon.icns")
let output = root.appendingPathComponent("Resources/AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", generated.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
try Data(contentsOf: generated).write(to: output, options: .atomic)
if CommandLine.arguments.count > 1 {
    try png(size: 512).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
print("Wrote \(output.path)")
