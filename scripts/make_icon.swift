import AppKit
import CoreGraphics

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetDir = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

let sourceURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Resources/LinkPulse.png")
guard let source = NSBitmapImageRep(data: try Data(contentsOf: sourceURL)),
      source.hasAlpha, source.pixelsWide == source.pixelsHigh,
      let artwork = source.cgImage else {
    fputs("Expected a square PNG with alpha at \(sourceURL.path)\n", stderr)
    exit(1)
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

    ctx.interpolationQuality = .high
    ctx.draw(artwork, in: CGRect(x: 0, y: 0, width: s, height: s))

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
