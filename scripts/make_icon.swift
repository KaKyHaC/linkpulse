import AppKit
import CoreGraphics

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetDir = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

func drawEthernetConnector(ctx: CGContext, tipX: CGFloat, centerY: CGFloat, unit s: CGFloat, facingRight: Bool) {
    // facingRight == true means left-side plug pointing right toward the pulse line
    let dir: CGFloat = facingRight ? 1.0 : -1.0
    let bodyW = s * 0.13
    let bodyH = s * 0.145
    let bodyX = facingRight ? (tipX - bodyW) : tipX
    let bodyRect = CGRect(x: bodyX, y: centerY - bodyH / 2, width: bodyW, height: bodyH)

    // Outer RJ-45 plug housing
    let housingPath = CGPath(roundedRect: bodyRect, cornerWidth: s * 0.022, cornerHeight: s * 0.022, transform: nil)
    ctx.saveGState()
    ctx.setFillColor(CGColor(red: 0.85, green: 0.93, blue: 0.98, alpha: 0.95))
    ctx.addPath(housingPath)
    ctx.fillPath()

    // Subtle dark border for crispness at small sizes
    ctx.setStrokeColor(CGColor(red: 0.06, green: 0.20, blue: 0.30, alpha: 0.65))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.addPath(housingPath)
    ctx.strokePath()

    // Latch/clip tab on top of plug
    let clipW = s * 0.055
    let clipH = s * 0.028
    let clipX = facingRight ? (tipX - bodyW * 0.72) : (tipX + bodyW * 0.17)
    let clipRect = CGRect(x: clipX, y: centerY + bodyH / 2 - s * 0.005, width: clipW, height: clipH)
    ctx.setFillColor(CGColor(red: 0.68, green: 0.84, blue: 0.92, alpha: 0.95))
    ctx.fill(clipRect)

    // Gold contact pins inside the plug
    let pinCount = 3
    let pinW = s * 0.042
    let pinH = max(1.2, s * 0.016)
    let pinStartX = facingRight ? (tipX - pinW - s * 0.012) : (tipX + s * 0.012)
    ctx.setFillColor(CGColor(red: 0.98, green: 0.78, blue: 0.24, alpha: 1.0))
    for i in 0..<pinCount {
        let offset = CGFloat(i - 1) * (s * 0.032)
        let pinRect = CGRect(x: pinStartX, y: centerY + offset - pinH / 2, width: pinW, height: pinH)
        ctx.fill(pinRect)
    }

    // Strain-relief collar toward the outer edge of icon
    let collarW = s * 0.045
    let collarH = s * 0.075
    let collarX = facingRight ? (bodyX - collarW + s * 0.006) : (bodyX + bodyW - s * 0.006)
    let collarRect = CGRect(x: collarX, y: centerY - collarH / 2, width: collarW, height: collarH)
    let collarPath = CGPath(roundedRect: collarRect, cornerWidth: s * 0.015, cornerHeight: s * 0.015, transform: nil)
    ctx.setFillColor(CGColor(red: 0.22, green: 0.92, blue: 0.68, alpha: 0.92))
    ctx.addPath(collarPath)
    ctx.fillPath()

    // Small glowing node where pulse line enters connector
    let nodeR = max(1.5, s * 0.022)
    ctx.setFillColor(CGColor(red: 0.30, green: 0.98, blue: 0.72, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: tipX + dir * s * 0.004 - nodeR, y: centerY - nodeR, width: nodeR * 2, height: nodeR * 2))
    ctx.restoreGState()
}

func renderIcon(size: Int, outputPath: String) throws {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }

    // 1. Rounded squircle background with deep navy -> ocean teal gradient
    let rect = CGRect(x: s * 0.06, y: s * 0.06, width: s * 0.88, height: s * 0.88)
    let bgPath = CGPath(roundedRect: rect, cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil)
    ctx.addPath(bgPath)
    ctx.clip()

    let gradColors = [
        CGColor(red: 0.05, green: 0.11, blue: 0.22, alpha: 1.0),
        CGColor(red: 0.04, green: 0.29, blue: 0.42, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: 0, y: s),
            end: CGPoint(x: s, y: 0),
            options: []
        )
    }

    // 2. Translucent Wi-Fi arcs on the background (network motif)
    let arcCenter = CGPoint(x: s * 0.50, y: s * 0.25)
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 0.55, green: 0.90, blue: 1.0, alpha: 0.22))
    ctx.setLineWidth(max(1.5, s * 0.045))
    ctx.setLineCap(.round)

    let radii: [CGFloat] = [s * 0.22, s * 0.36, s * 0.50]
    for r in radii {
        ctx.beginPath()
        ctx.addArc(
            center: arcCenter,
            radius: r,
            startAngle: CGFloat.pi * 0.24,
            endAngle: CGFloat.pi * 0.76,
            clockwise: false
        )
        ctx.strokePath()
    }
    let dotR = max(1.5, s * 0.036)
    ctx.setFillColor(CGColor(red: 0.55, green: 0.90, blue: 1.0, alpha: 0.26))
    ctx.fillEllipse(in: CGRect(x: arcCenter.x - dotR, y: arcCenter.y - dotR, width: dotR * 2, height: dotR * 2))
    ctx.restoreGState()

    // 3. Glowing pulse line connecting left & right Ethernet ports
    let centerY = s * 0.50
    let leftTipX = s * 0.235
    let rightTipX = s * 0.765

    func strokePulse(color: CGColor, width: CGFloat) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: leftTipX, y: centerY))
        ctx.addLine(to: CGPoint(x: s * 0.34, y: centerY))
        ctx.addLine(to: CGPoint(x: s * 0.42, y: s * 0.70))
        ctx.addLine(to: CGPoint(x: s * 0.52, y: s * 0.28))
        ctx.addLine(to: CGPoint(x: s * 0.61, y: s * 0.58))
        ctx.addLine(to: CGPoint(x: s * 0.67, y: centerY))
        ctx.addLine(to: CGPoint(x: rightTipX, y: centerY))
        ctx.strokePath()
    }

    // Soft outer glow + crisp core
    strokePulse(color: CGColor(red: 0.20, green: 0.95, blue: 0.68, alpha: 0.28), width: max(3.0, s * 0.115))
    strokePulse(color: CGColor(red: 0.28, green: 0.96, blue: 0.70, alpha: 1.0), width: max(2.0, s * 0.062))

    // 4. Ethernet RJ-45 plugs on both ends of the pulse line
    drawEthernetConnector(ctx: ctx, tipX: leftTipX, centerY: centerY, unit: s, facingRight: true)
    drawEthernetConnector(ctx: ctx, tipX: rightTipX, centerY: centerY, unit: s, facingRight: false)

    guard let image = ctx.makeImage() else {
        throw NSError(domain: "IconGen", code: 2)
    }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    try png.write(to: URL(fileURLWithPath: outputPath))
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (sz, name) in specs {
    try renderIcon(size: sz, outputPath: "\(iconsetDir)/\(name)")
}
print("Generated iconset at \(iconsetDir)")
