#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Generates high-precision vector macOS branding assets for Chiffres:
// - AppIcon.appiconset (all 10 macOS HIG icon sizes, 16px to 1024px)
// - AppIconPreview.imageset (for Splash Screen & About Window)
// - BrandMark.imageset (monochrome template mark matching user's calculator glyph)

let repoRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let assetsRoot = repoRoot.appendingPathComponent("App/Resources/Assets.xcassets", isDirectory: true)
let appIconDir = assetsRoot.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let iconPreviewDir = assetsRoot.appendingPathComponent("AppIconPreview.imageset", isDirectory: true)
let brandMarkDir = assetsRoot.appendingPathComponent("BrandMark.imageset", isDirectory: true)

let iosAppIconDir = repoRoot.appendingPathComponent("ChiffresIOS/Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

let fm = FileManager.default
for dir in [appIconDir, iconPreviewDir, brandMarkDir, iosAppIconDir] {
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
}

func makeBitmapContext(size: Int, opaque: Bool = false) -> CGContext {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let alphaInfo: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: alphaInfo.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

func writePNG(_ ctx: CGContext, to url: URL) throws {
    guard let img = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Failed to create PNG at \(url.path)")
    }
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else {
        fatalError("Failed to finalize PNG at \(url.path)")
    }
}

/// Draws a continuous-style macOS squircle path inside `rect`.
func squirclePath(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
    // Superellipse approximation matching Apple macOS Big Sur - Tahoe icon silhouette
    CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
}

/// Draws the minimalist geometric calculator mark faithfully matching the user's icon:
/// - Rounded outer bezel frame
/// - Top horizontal capsule display
/// - 3x3 circular buttons with bottom-right two merged into a tall vertical capsule
func drawCalculatorGlyph(
    in ctx: CGContext,
    center: CGPoint,
    height: CGFloat,
    primaryColor: CGColor,
    accentColor: CGColor,
    withSubtleDepth: Bool
) {
    let w = height * 0.80
    let h = height
    let frameRect = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
    let strokeW = height * 0.098
    let outerRadius = height * 0.165

    // Note: CoreGraphics Y is bottom-up (0 = bottom, height = top)
    let innerRect = frameRect.insetBy(dx: strokeW / 2, dy: strokeW / 2)

    ctx.saveGState()
    if withSubtleDepth {
        ctx.setShadow(
            offset: CGSize(width: 0, height: -height * 0.022),
            blur: height * 0.045,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42)
        )
    }

    // 1. Outer rounded frame
    ctx.setStrokeColor(primaryColor)
    ctx.setLineWidth(strokeW)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    let bezelPath = CGPath(roundedRect: innerRect, cornerWidth: outerRadius - strokeW * 0.3, cornerHeight: outerRadius - strokeW * 0.3, transform: nil)
    ctx.addPath(bezelPath)
    ctx.strokePath()

    // Inner clear working area inside stroke
    let workW = w - strokeW * 2
    let workH = h - strokeW * 2
    let padX = workW * 0.155
    let padTop = workH * 0.135
    let padBottom = workH * 0.135

    let contentW = workW - padX * 2
    let contentLeft = frameRect.minX + strokeW + padX
    let contentTopY = frameRect.maxY - strokeW - padTop
    let contentBottomY = frameRect.minY + strokeW + padBottom

    // 2. Top display pill
    let displayH = height * 0.105
    let displayRect = CGRect(
        x: contentLeft,
        y: contentTopY - displayH,
        width: contentW,
        height: displayH
    )
    let displayPath = CGPath(roundedRect: displayRect, cornerWidth: displayH / 2, cornerHeight: displayH / 2, transform: nil)
    ctx.setFillColor(primaryColor)
    ctx.addPath(displayPath)
    ctx.fillPath()

    // 3. 3x3 key grid below display
    let gridTopY = displayRect.minY - height * 0.095
    let gridBottomY = contentBottomY
    let dotD = height * 0.102
    let dotR = dotD / 2

    let colCenters: [CGFloat] = [
        contentLeft + dotR,
        contentLeft + contentW / 2,
        contentLeft + contentW - dotR
    ]

    // Rows ordered top -> bottom (in CG bottom-up coordinates: row 0 is highest Y, row 2 is lowest Y)
    let row0Y = gridTopY - dotR
    let row2Y = gridBottomY + dotR
    let row1Y = (row0Y + row2Y) / 2
    let rowCenters: [CGFloat] = [row0Y, row1Y, row2Y]

    // Draw 7 circular dots (all except col=2, row=1 and col=2, row=2 which merge into the tall accent pill)
    ctx.setFillColor(primaryColor)
    for row in 0..<3 {
        for col in 0..<3 {
            if col == 2 && (row == 1 || row == 2) { continue }
            let dotRect = CGRect(
                x: colCenters[col] - dotR,
                y: rowCenters[row] - dotR,
                width: dotD,
                height: dotD
            )
            ctx.fillEllipse(in: dotRect)
        }
    }

    // 4. Tall vertical Enter/= pill (col=2, spanning row 1 & row 2) in refined Swiss Vermilion accent!
    let pillBottom = row2Y - dotR
    let pillTop = row1Y + dotR
    let pillRect = CGRect(
        x: colCenters[2] - dotR,
        y: pillBottom,
        width: dotD,
        height: pillTop - pillBottom
    )
    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: dotR, cornerHeight: dotR, transform: nil)
    ctx.setFillColor(accentColor)
    ctx.addPath(pillPath)
    ctx.fillPath()

    ctx.restoreGState()
}

/// Renders the full macOS HIG App Icon at `px` × `px`.
func renderAppIcon(size px: Int) -> CGContext {
    let ctx = makeBitmapContext(size: px)
    let s = CGFloat(px)

    // Apple HIG macOS icon plate: 824/1024 centered squircle (leaves room for Dock shadow)
    let plateSize = s * (824.0 / 1024.0)
    let plateOrigin = (s - plateSize) / 2.0
    let plateRect = CGRect(x: plateOrigin, y: plateOrigin, width: plateSize, height: plateSize)
    let cornerR = plateSize * 0.225
    let platePath = squirclePath(in: plateRect, cornerRadius: cornerR)

    // 1. Ambient drop shadow behind squircle
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.014),
        blur: s * 0.032,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34)
    )
    ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.105, blue: 0.12, alpha: 1.0))
    ctx.addPath(platePath)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clipped studio anodized obsidian-graphite gradient background
    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()

    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let bgColors = [
        CGColor(srgbRed: 0.185, green: 0.195, blue: 0.220, alpha: 1.0), // Top graphite sheen
        CGColor(srgbRed: 0.105, green: 0.112, blue: 0.128, alpha: 1.0), // Mid obsidian
        CGColor(srgbRed: 0.068, green: 0.072, blue: 0.085, alpha: 1.0)  // Deep base
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.52, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: s / 2, y: plateRect.maxY),
        end: CGPoint(x: s / 2, y: plateRect.minY),
        options: []
    )

    // Subtle radial top studio glow
    let glowColors = [
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.095),
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: s * 0.5, y: plateRect.maxY * 0.96),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.5, y: plateRect.maxY * 0.72),
        endRadius: plateSize * 0.68,
        options: []
    )

    // Subtle Swiss architectural micro-grid line accent near bottom? No — keep pure Dieter Rams minimalism!

    // 3. Crisp inner specular rim highlight
    let rimRect = plateRect.insetBy(dx: max(1, s * 0.0025), dy: max(1, s * 0.0025))
    let rimPath = squirclePath(in: rimRect, cornerRadius: cornerR - max(1, s * 0.0025))
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1.0, s * 0.003))
    ctx.addPath(rimPath)
    ctx.strokePath()

    ctx.restoreGState()

    // 4. Centered minimalist calculator mark in luminous Swiss Ivory + Braun/Swiss Vermilion Enter pill
    let ivory = CGColor(srgbRed: 0.972, green: 0.968, blue: 0.955, alpha: 1.0)
    let swissVermilion = CGColor(srgbRed: 0.902, green: 0.286, blue: 0.212, alpha: 1.0) // #E64936
    drawCalculatorGlyph(
        in: ctx,
        center: CGPoint(x: s / 2.0, y: s / 2.0),
        height: plateSize * 0.565,
        primaryColor: ivory,
        accentColor: swissVermilion,
        withSubtleDepth: px >= 64
    )

    return ctx
}

/// Renders the full-bleed opaque iOS App Icon at `px` × `px` (iOS applies the squircle mask itself).
func renderIOSAppIcon(size px: Int) -> CGContext {
    let ctx = makeBitmapContext(size: px, opaque: true)
    let s = CGFloat(px)
    let fullRect = CGRect(x: 0, y: 0, width: s, height: s)

    // 1. Full-bleed studio anodized obsidian-graphite gradient background
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let bgColors = [
        CGColor(srgbRed: 0.185, green: 0.195, blue: 0.220, alpha: 1.0), // Top graphite sheen
        CGColor(srgbRed: 0.105, green: 0.112, blue: 0.128, alpha: 1.0), // Mid obsidian
        CGColor(srgbRed: 0.068, green: 0.072, blue: 0.085, alpha: 1.0)  // Deep base
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.52, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: s / 2, y: fullRect.maxY),
        end: CGPoint(x: s / 2, y: fullRect.minY),
        options: []
    )

    // Subtle radial top studio glow
    let glowColors = [
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.095),
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: s * 0.5, y: s * 0.96),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.5, y: s * 0.72),
        endRadius: s * 0.68,
        options: []
    )

    // 2. Centered minimalist calculator mark at the same proportion as macOS plateSize * 0.565
    let ivory = CGColor(srgbRed: 0.972, green: 0.968, blue: 0.955, alpha: 1.0)
    let swissVermilion = CGColor(srgbRed: 0.902, green: 0.286, blue: 0.212, alpha: 1.0) // #E64936
    drawCalculatorGlyph(
        in: ctx,
        center: CGPoint(x: s / 2.0, y: s / 2.0),
        height: s * 0.565,
        primaryColor: ivory,
        accentColor: swissVermilion,
        withSubtleDepth: px >= 64
    )

    return ctx
}

// 1. Generate all 10 macOS AppIcon sizes
let iconSpecs: [(size: Int, scale: Int, filename: String)] = [
    (16, 1, "icon_16x16.png"),
    (16, 2, "icon_16x16@2x.png"),
    (32, 1, "icon_32x32.png"),
    (32, 2, "icon_32x32@2x.png"),
    (128, 1, "icon_128x128.png"),
    (128, 2, "icon_128x128@2x.png"),
    (256, 1, "icon_256x256.png"),
    (256, 2, "icon_256x256@2x.png"),
    (512, 1, "icon_512x512.png"),
    (512, 2, "icon_512x512@2x.png")
]

var iconJsonEntries: [[String: String]] = []
for spec in iconSpecs {
    let pixels = spec.size * spec.scale
    let ctx = renderAppIcon(size: pixels)
    try writePNG(ctx, to: appIconDir.appendingPathComponent(spec.filename))
    iconJsonEntries.append([
        "filename": spec.filename,
        "idiom": "mac",
        "scale": "\(spec.scale)x",
        "size": "\(spec.size)x\(spec.size)"
    ])
}

let appIconContents: [String: Any] = [
    "images": iconJsonEntries,
    "info": ["author": "xcode", "version": 1]
]
let appIconData = try JSONSerialization.data(withJSONObject: appIconContents, options: [.prettyPrinted, .sortedKeys])
try appIconData.write(to: appIconDir.appendingPathComponent("Contents.json"))

// 2. Generate AppIconPreview.imageset (for Splash Screen & About Window)
try writePNG(renderAppIcon(size: 256), to: iconPreviewDir.appendingPathComponent("AppIconPreview.png"))
try writePNG(renderAppIcon(size: 512), to: iconPreviewDir.appendingPathComponent("AppIconPreview@2x.png"))
let previewContents: [String: Any] = [
    "images": [
        ["filename": "AppIconPreview.png", "idiom": "universal", "scale": "1x"],
        ["filename": "AppIconPreview@2x.png", "idiom": "universal", "scale": "2x"]
    ],
    "info": ["author": "xcode", "version": 1]
]
try JSONSerialization.data(withJSONObject: previewContents, options: [.prettyPrinted, .sortedKeys])
    .write(to: iconPreviewDir.appendingPathComponent("Contents.json"))

// 3. Generate BrandMark.imageset (monochrome template mark for toolbar/sidebar/empty states)
for (scale, px, fname) in [(1, 64, "BrandMark.png"), (2, 128, "BrandMark@2x.png"), (3, 192, "BrandMark@3x.png")] {
    let ctx = makeBitmapContext(size: px)
    let black = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    drawCalculatorGlyph(
        in: ctx,
        center: CGPoint(x: CGFloat(px) / 2, y: CGFloat(px) / 2),
        height: CGFloat(px) * 0.84,
        primaryColor: black,
        accentColor: black,
        withSubtleDepth: false
    )
    try writePNG(ctx, to: brandMarkDir.appendingPathComponent(fname))
    _ = scale
}
let markContents: [String: Any] = [
    "images": [
        ["filename": "BrandMark.png", "idiom": "universal", "scale": "1x"],
        ["filename": "BrandMark@2x.png", "idiom": "universal", "scale": "2x"],
        ["filename": "BrandMark@3x.png", "idiom": "universal", "scale": "3x"]
    ],
    "info": ["author": "xcode", "version": 1],
    "properties": ["template-rendering-intent": "template"]
]
try JSONSerialization.data(withJSONObject: markContents, options: [.prettyPrinted, .sortedKeys])
    .write(to: brandMarkDir.appendingPathComponent("Contents.json"))

// 4. Generate full-bleed opaque iOS AppIcon (1024x1024)
try writePNG(renderIOSAppIcon(size: 1024), to: iosAppIconDir.appendingPathComponent("AppIcon-1024.png"))

print("Generated macOS AppIcon.appiconset (10 sizes), iOS AppIcon-1024.png, AppIconPreview.imageset, and BrandMark.imageset successfully.")
