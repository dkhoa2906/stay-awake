#!/usr/bin/env swift
import Cocoa

func drawAwakeEmblem(in cg: CGContext, center: CGPoint, scale s: CGFloat, strokeColor: NSColor, coreTop: NSColor, coreBottom: NSColor) {
    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.scaleBy(x: s, y: s)

    // Soft sky-blue ambient halo behind core
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let haloColors = [
        coreBottom.withAlphaComponent(0.24).cgColor,
        coreBottom.withAlphaComponent(0.0).cgColor,
    ] as CFArray
    if let halo = CGGradient(colorsSpace: colorSpace, colors: haloColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            halo,
            startCenter: .zero,
            startRadius: 20,
            endCenter: .zero,
            endRadius: 240,
            options: []
        )
    }

    // Minimalist geometric aperture / open-eye arcs (cubic Beziers)
    let w: CGFloat = 250
    let h: CGFloat = 155
    let aperture = CGMutablePath()
    aperture.move(to: CGPoint(x: -w, y: 0))
    aperture.addCurve(
        to: CGPoint(x: w, y: 0),
        control1: CGPoint(x: -w * 0.45, y: h),
        control2: CGPoint(x: w * 0.45, y: h)
    )
    aperture.move(to: CGPoint(x: -w, y: 0))
    aperture.addCurve(
        to: CGPoint(x: w, y: 0),
        control1: CGPoint(x: -w * 0.45, y: -h),
        control2: CGPoint(x: w * 0.45, y: -h)
    )

    cg.addPath(aperture)
    cg.setStrokeColor(strokeColor.cgColor)
    cg.setLineWidth(38)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.strokePath()

    // Center awake core (gradient circle)
    let coreR: CGFloat = 76
    let coreRect = CGRect(x: -coreR, y: -coreR, width: coreR * 2, height: coreR * 2)
    cg.saveGState()
    cg.addEllipse(in: coreRect)
    cg.clip()
    let coreColors = [coreTop.cgColor, coreBottom.cgColor] as CFArray
    if let coreGrad = CGGradient(colorsSpace: colorSpace, colors: coreColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            coreGrad,
            start: CGPoint(x: 0, y: -coreR),
            end: CGPoint(x: 0, y: coreR),
            options: []
        )
    }
    cg.restoreGState()

    // Tiny crisp specular dot inside core
    let specRect = CGRect(x: 16, y: 18, width: 22, height: 22)
    cg.setFillColor(NSColor.white.withAlphaComponent(0.72).cgColor)
    cg.fillEllipse(in: specRect)

    cg.restoreGState()
}

func renderIcon(pixelSize: Int, pointSize: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pointSize, height: pointSize)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let s = CGFloat(pointSize)
    let scale = s / 1024.0
    cg.scaleBy(x: scale, y: scale)

    let inset: CGFloat = 100
    let box = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
    let radius: CGFloat = 186
    let squircle = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle soft shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 30,
        color: NSColor(calibratedRed: 0.06, green: 0.12, blue: 0.24, alpha: 0.22).cgColor
    )
    cg.addPath(squircle)
    cg.setFillColor(NSColor.white.cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    // Minimalist pale ice-blue / alabaster gradient background
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.91, green: 0.95, blue: 0.99, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.99, green: 0.995, blue: 1.0, alpha: 1.0).cgColor,
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 512, y: box.minY),
            end: CGPoint(x: 512, y: box.maxY),
            options: []
        )
    }

    // Crisp hairline border
    cg.addPath(squircle)
    cg.setStrokeColor(NSColor(calibratedRed: 0.78, green: 0.85, blue: 0.94, alpha: 0.9).cgColor)
    cg.setLineWidth(6)
    cg.strokePath()

    // Minimalist geometric Awake Aperture + Cobalt Core
    drawAwakeEmblem(
        in: cg,
        center: CGPoint(x: 512, y: 512),
        scale: 1.0,
        strokeColor: NSColor(calibratedRed: 0.08, green: 0.13, blue: 0.22, alpha: 1.0),
        coreTop: NSColor(calibratedRed: 0.15, green: 0.39, blue: 0.92, alpha: 1.0),
        coreBottom: NSColor(calibratedRed: 0.22, green: 0.71, blue: 0.97, alpha: 1.0)
    )

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func renderGitHubCover(width: Int = 1280, height: Int = 640) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: width, height: height)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let w = CGFloat(width)
    let h = CGFloat(height)
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Very pale blue / warm alabaster-beige white gradient background
    let bgColors = [
        NSColor(calibratedRed: 0.965, green: 0.960, blue: 0.945, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.965, green: 0.980, blue: 0.996, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.915, green: 0.953, blue: 0.992, alpha: 1.0).cgColor,
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.48, 1.0]) {
        cg.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: w, y: h),
            options: []
        )
    }

    // Subtle soft ambient blue-white radial glow
    let glowColors = [
        NSColor(calibratedRed: 0.78, green: 0.89, blue: 0.99, alpha: 0.45).cgColor,
        NSColor(calibratedRed: 0.78, green: 0.89, blue: 0.99, alpha: 0.0).cgColor,
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: w * 0.5, y: h * 0.58),
            startRadius: 20,
            endCenter: CGPoint(x: w * 0.5, y: h * 0.58),
            endRadius: 520,
            options: []
        )
    }

    // Minimalist hairline concentric rings
    cg.setStrokeColor(NSColor(calibratedRed: 0.55, green: 0.68, blue: 0.85, alpha: 0.14).cgColor)
    cg.setLineWidth(1)
    cg.strokeEllipse(in: CGRect(x: w/2 - 260, y: h/2 - 260, width: 520, height: 520))
    cg.strokeEllipse(in: CGRect(x: w/2 - 380, y: h/2 - 380, width: 760, height: 760))

    // Draw centered AppIcon squircle
    let iconRep = renderIcon(pixelSize: 440, pointSize: 440)
    if let iconCG = iconRep.cgImage {
        let iconSize: CGFloat = 176
        cg.draw(iconCG, in: CGRect(x: (w - iconSize) / 2, y: h * 0.51, width: iconSize, height: iconSize))
    }

    // Clean modern typography
    let titleFont = NSFont.systemFont(ofSize: 64, weight: .semibold)
    let titleAttr: [NSAttributedString.Key: Any] = [
        .font: titleFont,
        .foregroundColor: NSColor(calibratedRed: 0.07, green: 0.11, blue: 0.19, alpha: 1.0),
        .kern: -1.6,
    ]
    let titleStr = NSAttributedString(string: "Stay Awake", attributes: titleAttr)
    let titleSize = titleStr.size()
    titleStr.draw(at: NSPoint(x: (w - titleSize.width) / 2, y: h * 0.35))

    let subFont = NSFont.systemFont(ofSize: 22, weight: .regular)
    let subAttr: [NSAttributedString.Key: Any] = [
        .font: subFont,
        .foregroundColor: NSColor(calibratedRed: 0.33, green: 0.41, blue: 0.52, alpha: 1.0),
    ]
    let subStr = NSAttributedString(string: "Minimalist macOS Keep-Awake & MCP Server for Remote Work", attributes: subAttr)
    let subSize = subStr.size()
    subStr.draw(at: NSPoint(x: (w - subSize.width) / 2, y: h * 0.27))

    // Minimalist pill chips
    let pills = ["Screen-Off Mode", "Auto-Off Timer", "Battery Guard", "Claude Code MCP"]
    let pillFont = NSFont.systemFont(ofSize: 15, weight: .medium)
    let pillAttr: [NSAttributedString.Key: Any] = [
        .font: pillFont,
        .foregroundColor: NSColor(calibratedRed: 0.18, green: 0.27, blue: 0.40, alpha: 1.0),
    ]
    let pillStrings = pills.map { NSAttributedString(string: $0, attributes: pillAttr) }
    let pillPadX: CGFloat = 18
    let pillH: CGFloat = 34
    let gap: CGFloat = 12
    let pillWidths = pillStrings.map { $0.size().width + pillPadX * 2 }
    let totalW = pillWidths.reduce(0, +) + gap * CGFloat(pills.count - 1)
    var curX = (w - totalW) / 2
    let pillY = h * 0.14

    for (idx, pStr) in pillStrings.enumerated() {
        let pw = pillWidths[idx]
        let rect = CGRect(x: curX, y: pillY, width: pw, height: pillH)
        let path = CGPath(roundedRect: rect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)
        cg.addPath(path)
        cg.setFillColor(NSColor.white.withAlphaComponent(0.75).cgColor)
        cg.fillPath()
        cg.addPath(path)
        cg.setStrokeColor(NSColor(calibratedRed: 0.72, green: 0.82, blue: 0.94, alpha: 0.8).cgColor)
        cg.setLineWidth(1)
        cg.strokePath()

        let textSize = pStr.size()
        pStr.draw(at: NSPoint(x: curX + (pw - textSize.width) / 2, y: pillY + (pillH - textSize.height) / 2 + 1))
        curX += pw + gap
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate-icon.swift <output_iconset_dir> [cover_png_path]\n", stderr)
    exit(1)
}

let iconsetDir = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

let specs: [(String, Int, Int)] = [
    ("icon_16x16.png", 16, 16),
    ("icon_16x16@2x.png", 32, 16),
    ("icon_32x32.png", 32, 32),
    ("icon_32x32@2x.png", 64, 32),
    ("icon_128x128.png", 128, 128),
    ("icon_128x128@2x.png", 256, 128),
    ("icon_256x256.png", 256, 256),
    ("icon_256x256@2x.png", 512, 256),
    ("icon_512x512.png", 512, 512),
    ("icon_512x512@2x.png", 1024, 512),
]

for (filename, pxSize, ptSize) in specs {
    let rep = renderIcon(pixelSize: pxSize, pointSize: ptSize)
    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode \(filename)\n", stderr)
        exit(1)
    }
    try pngData.write(to: iconsetDir.appendingPathComponent(filename))
}

if args.count >= 3 {
    let coverPath = URL(fileURLWithPath: args[2])
    try FileManager.default.createDirectory(at: coverPath.deletingLastPathComponent(), withIntermediateDirectories: true)
    let coverRep = renderGitHubCover()
    if let coverData = coverRep.representation(using: .png, properties: [:]) {
        try coverData.write(to: coverPath)
        print("Generated cover at \(coverPath.path)")
    }
}

print("Generated iconset at \(iconsetDir.path)")
