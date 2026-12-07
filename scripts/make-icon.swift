#!/usr/bin/env swift
// Genera el icono de la app (varias ventanas de terminal superpuestas, tonos cálidos sobre
// fondo oscuro) en Taller/Assets.xcassets/AppIcon.appiconset.
//
//   swift scripts/make-icon.swift
//
// Dibuja a 1024 px con CoreGraphics y reescala al resto de tamaños de macOS.

import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Taller/Assets.xcassets/AppIcon.appiconset")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Una ventana de terminal: cuerpo, barra de título con tres puntos y líneas de texto.
func drawWindow(_ ctx: CGContext, frame: CGRect, body: UInt32, bar: UInt32, border: UInt32,
                lines: [(width: CGFloat, color: UInt32)], prompt: Bool) {
    let radius: CGFloat = 38
    // Sombra
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: color(0x000000, 0.55))
    ctx.addPath(roundedRect(frame, radius))
    ctx.setFillColor(color(body))
    ctx.fillPath()
    ctx.restoreGState()

    // Barra de título
    let barHeight: CGFloat = 64
    ctx.saveGState()
    ctx.addPath(roundedRect(frame, radius))
    ctx.clip()
    ctx.setFillColor(color(bar))
    ctx.fill(CGRect(x: frame.minX, y: frame.maxY - barHeight, width: frame.width, height: barHeight))
    ctx.restoreGState()

    for (i, dot) in [0xF0706A, 0xF2C14E, 0x5FC66B].enumerated() {
        let d: CGFloat = 20
        ctx.setFillColor(color(UInt32(dot)))
        ctx.fillEllipse(in: CGRect(x: frame.minX + 34 + CGFloat(i) * 34, y: frame.maxY - barHeight / 2 - d / 2, width: d, height: d))
    }

    // Borde fino
    ctx.addPath(roundedRect(frame.insetBy(dx: 1.5, dy: 1.5), radius - 1.5))
    ctx.setStrokeColor(color(border))
    ctx.setLineWidth(3)
    ctx.strokePath()

    // Contenido
    var y = frame.maxY - barHeight - 62
    let x = frame.minX + 46
    if prompt {
        // ›_ en ámbar
        ctx.setStrokeColor(color(0xF5A55A))
        ctx.setLineWidth(18)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: x, y: y + 26))
        ctx.addLine(to: CGPoint(x: x + 38, y: y))
        ctx.addLine(to: CGPoint(x: x, y: y - 26))
        ctx.strokePath()
        ctx.setFillColor(color(0xF5A55A))
        ctx.fill(CGRect(x: x + 66, y: y - 30, width: 62, height: 16))
        y -= 84
    }
    for line in lines {
        ctx.setFillColor(color(line.color))
        ctx.addPath(roundedRect(CGRect(x: x, y: y - 8, width: line.width, height: 16), 8))
        ctx.fillPath()
        y -= 44
    }
}

func render(size: Int = 1024) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let s = CGFloat(size) / 1024
    ctx.scaleBy(x: s, y: s)

    // Placa del icono (rejilla de macOS: 824 px con 100 px de margen).
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(roundedRect(plate, 185))
    ctx.setFillColor(color(0x15161A))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(roundedRect(plate, 185))
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(0x2A2320), color(0x121316)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 200, y: 924), end: CGPoint(x: 824, y: 100), options: [])
    // Brillo cálido arriba a la izquierda
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [color(0xF5A55A, 0.28), color(0xF5A55A, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 300, y: 820), startRadius: 0,
                           endCenter: CGPoint(x: 300, y: 820), endRadius: 520, options: [])

    // Tres ventanas en diagonal: las de atrás más apagadas. Ocupan x 190…770: se centran.
    ctx.translateBy(x: 32, y: 0)
    drawWindow(ctx, frame: CGRect(x: 300, y: 470, width: 470, height: 330), body: 0x24252B, bar: 0x2E3037,
               border: 0x3A3C44, lines: [(220, 0x3E4048), (300, 0x3E4048)], prompt: false)
    drawWindow(ctx, frame: CGRect(x: 250, y: 360, width: 490, height: 350), body: 0x1D1E23, bar: 0x292B31,
               border: 0x3A3C44, lines: [(260, 0x4A4C55), (180, 0x4A4C55)], prompt: false)
    drawWindow(ctx, frame: CGRect(x: 190, y: 220, width: 540, height: 400), body: 0x0F1013, bar: 0x1F2025,
               border: 0x4D4F58, lines: [(300, 0x8A6A4C), (220, 0x5C5F68), (260, 0x5C5F68)], prompt: true)
    ctx.restoreGState()

    // Filo de la placa
    ctx.addPath(roundedRect(plate.insetBy(dx: 1, dy: 1), 184))
    ctx.setStrokeColor(color(0xFFFFFF, 0.08))
    ctx.setLineWidth(2)
    ctx.strokePath()

    return rep
}

func resized(_ rep: NSBitmapImageRep, to px: Int) -> Data {
    let target = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: target)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    let image = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
    image.addRepresentation(rep)
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return target.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let master = render()
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try resized(master, to: px).write(to: output.appendingPathComponent(name))
        images.append(["size": "\(points)x\(points)", "idiom": "mac", "filename": name, "scale": "\(scale)x"])
    }
}
let contents: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: output.appendingPathComponent("Contents.json"))
let catalog = output.deletingLastPathComponent().appendingPathComponent("Contents.json")
if !FileManager.default.fileExists(atPath: catalog.path) {
    try #"{"info":{"author":"xcode","version":1}}"#.write(to: catalog, atomically: true, encoding: .utf8)
}
print("Icono generado en \(output.path)")
