// Draws the app icon into an .iconset folder. Usage: swift icon.swift <folder>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(points * scale)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let tile = NSRect(x: 0, y: 0, width: px, height: px).insetBy(dx: px * 0.1, dy: px * 0.1)
        let shape = NSBezierPath(roundedRect: tile, xRadius: px * 0.18, yRadius: px * 0.18)
        NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.55, blue: 0.45, alpha: 1),
                   ending: NSColor(srgbRed: 0.03, green: 0.27, blue: 0.27, alpha: 1))!.draw(in: shape, angle: -90)
        let config = NSImage.SymbolConfiguration(pointSize: px * 0.38, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        let hare = NSImage(systemSymbolName: "hare.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
        hare.draw(in: NSRect(x: (px - hare.size.width) / 2, y: (px - hare.size.height) / 2,
                             width: hare.size.width, height: hare.size.height))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
