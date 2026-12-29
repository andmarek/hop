import SwiftUI

struct Theme: Identifiable, Equatable {
    enum Surface: Equatable {
        /// Liquid Glass (a blur before macOS 26), optionally tinted.
        case glass(tint: Color?)
        case solid
    }

    let id: String
    let name: String
    /// nil follows the system's light or dark appearance.
    let isDark: Bool?
    let surface: Surface
    /// Painted top to bottom over the surface.
    let fill: [Color]
    let text: Color
    let secondary: Color
    let accent: Color
    let selection: [Color]
    let selectionText: Color
    let border: Color
    var radius: CGFloat = 22
    var design: Font.Design = .default
    /// Strength of the light cast by the selected app's icon; 0 for none.
    var glow = 0.0
    /// Drops the dividers and the footer.
    var isMinimal = false

    var isGlass: Bool { surface != .solid }
    var colorScheme: ColorScheme? { isDark.map { $0 ? .dark : .light } }
    var appearance: NSAppearance? { isDark.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) } }

    /// The first is the default.
    static let all: [Theme] = [
        Theme(id: "aurora", name: "Aurora", isDark: true, surface: .glass(tint: hex(0x0A2A33, 0.42)),
              fill: [hex(0x06202B, 0.22), hex(0x04101C, 0.44)], text: hex(0xEAF7F3), secondary: hex(0xA3C4C0),
              accent: hex(0x63E6C2), selection: [hex(0x63E6C2, 0.30), hex(0x4FB8DC, 0.20)], selectionText: .white,
              border: .white.opacity(0.14), glow: 0.34),
        Theme(id: "glass", name: "Glass", isDark: nil, surface: .glass(tint: nil),
              fill: [Color(nsColor: .windowBackgroundColor).opacity(0.24), Color(nsColor: .windowBackgroundColor).opacity(0.32)],
              text: .primary, secondary: .secondary, accent: .primary,
              selection: [.primary.opacity(0.13), .primary.opacity(0.09)], selectionText: .primary,
              border: .primary.opacity(0.10), glow: 0.16),
        Theme(id: "plain", name: "Plain", isDark: nil, surface: .solid,
              fill: [Color(nsColor: .textBackgroundColor), Color(nsColor: .textBackgroundColor)],
              text: .primary, secondary: .secondary, accent: .secondary,
              selection: [.primary.opacity(0.08), .primary.opacity(0.08)], selectionText: .primary,
              border: .primary.opacity(0.12), radius: 14, isMinimal: true),
        Theme(id: "porcelain", name: "Porcelain", isDark: false, surface: .solid,
              fill: [hex(0xFAFBFD), hex(0xF0F3F8)], text: hex(0x14213D), secondary: hex(0x5A6883),
              accent: hex(0x2350C8), selection: [hex(0x2350C8), hex(0x2350C8)], selectionText: .white,
              border: hex(0x14213D, 0.13), radius: 16),
        Theme(id: "claret", name: "Claret", isDark: true, surface: .glass(tint: hex(0x3A0E18, 0.6)),
              fill: [hex(0x2E0B14, 0.46), hex(0x18060B, 0.62)], text: hex(0xF5E9E0), secondary: hex(0xCBAAA4),
              accent: hex(0xE8A798), selection: [hex(0xF5E9E0, 0.18), hex(0xF5E9E0, 0.11)], selectionText: .white,
              border: hex(0xF5E9E0, 0.14), glow: 0.22),
        Theme(id: "amber", name: "Amber", isDark: true, surface: .solid,
              fill: [hex(0x171411), hex(0x12100D)], text: hex(0xE9E2D6), secondary: hex(0x9C9284),
              accent: hex(0xFFB547), selection: [hex(0xFFB547, 0.15), hex(0xFFB547, 0.15)], selectionText: hex(0xFFC876),
              border: hex(0xE9E2D6, 0.12), radius: 10, design: .monospaced),
    ]

    static func find(_ id: String) -> Theme { all.first { $0.id == id } ?? all[0] }

    private static func hex(_ rgb: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255,
              blue: Double(rgb & 0xFF) / 255, opacity: opacity)
    }
}

/// What sits between a theme's surface and the launcher's content: tint, glow and border.
struct ThemeBackground: View {
    let theme: Theme
    let glow: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
        ZStack {
            LinearGradient(colors: theme.fill, startPoint: .top, endPoint: .bottom)
            if theme.glow > 0 {
                RadialGradient(colors: [glow.opacity(theme.glow), glow.opacity(theme.glow * 0.3), .clear],
                               center: UnitPoint(x: 0.12, y: -0.1), startRadius: 0, endRadius: 460)
            }
        }
        .clipShape(shape)
        // Liquid Glass draws its own bright edge.
        .overlay { if !theme.isGlass { shape.strokeBorder(theme.border, lineWidth: 1) } }
    }
}

extension View {
    /// The theme's surface for use inside a window. The launcher panel has its own, which sees through to the desktop.
    @ViewBuilder func themeSurface(_ theme: Theme) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
        switch theme.surface {
        case .solid: self
        case .glass(let tint):
            if #available(macOS 26, *) { glassEffect(.regular.tint(tint), in: shape) }
            else { background(.regularMaterial, in: shape) }
        }
    }
}

extension NSImage {
    /// A copy already drawn at one size (for Retina screens), so showing it is only a copy of pixels.
    func rasterized(points: Int) -> NSImage {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: points * 2, pixelsHigh: points * 2, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return self }
        rep.size = NSSize(width: points, height: points)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        draw(in: NSRect(origin: .zero, size: rep.size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    /// The icon's most characteristic color: an average weighted toward vivid pixels. Nil if it is mostly gray.
    var vividColor: Color? {
        let side = 24
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for x in 0..<side {
            for y in 0..<side {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                let weight = pow(c.saturationComponent, 2) * c.brightnessComponent * c.alphaComponent
                r += c.redComponent * weight; g += c.greenComponent * weight; b += c.blueComponent * weight
                total += weight
            }
        }
        guard total > Double(side * side) * 0.02 else { return nil }
        return Color(.sRGB, red: r / total, green: g / total, blue: b / total)
    }
}
