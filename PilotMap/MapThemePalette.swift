import AppKit
import SwiftUI
import Observation
import PilotMapCore

// MARK: - Hex Color Conversion

extension NSColor {
    convenience init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6 || cleaned.count == 8, let val = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let r, g, b, a: CGFloat
        if cleaned.count == 6 {
            r = CGFloat((val >> 16) & 0xFF) / 255.0
            g = CGFloat((val >> 8) & 0xFF) / 255.0
            b = CGFloat(val & 0xFF) / 255.0
            a = 1.0
        } else {
            r = CGFloat((val >> 24) & 0xFF) / 255.0
            g = CGFloat((val >> 16) & 0xFF) / 255.0
            b = CGFloat((val >> 8) & 0xFF) / 255.0
            a = CGFloat(val & 0xFF) / 255.0
        }
        self.init(srgbRed: r, green: g, blue: b, alpha: a)
    }

    func toHexString() -> String {
        guard let c = usingColorSpace(.sRGB) else { return "#4F46E5" }
        let r = Int((max(0, min(1, c.redComponent)) * 255.0).rounded())
        let g = Int((max(0, min(1, c.greenComponent)) * 255.0).rounded())
        let b = Int((max(0, min(1, c.blueComponent)) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

extension Color {
    init(hex: String) {
        if let ns = NSColor(hex: hex) {
            self.init(nsColor: ns)
        } else {
            self = .accentColor
        }
    }

    func toHexString() -> String {
        NSColor(self).toHexString()
    }
}

// MARK: - Resolved Theme Colors

struct ResolvedThemeColors {
    let isDark: Bool
    let canvasBg: NSColor
    let gridColor: NSColor
    let showGrid: Bool
    let rootFill: NSColor
    let rootText: NSColor
    let nodeFill: NSColor
    let nodeText: NSColor
    let nodeBorder: NSColor
    let branchPalette: [NSColor]
    let defaultShape: TopicShape
    let defaultBranchStyle: BranchLineStyle

    func branchColor(at index: Int) -> NSColor {
        guard !branchPalette.isEmpty else { return .systemIndigo }
        let count = branchPalette.count
        return branchPalette[((index % count) + count) % count]
    }

    func mainFill(for branchColor: NSColor) -> NSColor {
        if isDark {
            return branchColor.withAlphaComponent(0.24)
        }
        return branchColor.blended(withFraction: 0.86, of: .white) ?? .white
    }

    static func resolve(theme: MapTheme, systemIsDark: Bool) -> ResolvedThemeColors {
        let palette = theme.branchPaletteHex.compactMap { NSColor(hex: $0) }
        let fallbackPalette = MapPalette.branchNSColors

        if theme.isAdaptive && systemIsDark {
            return ResolvedThemeColors(
                isDark: true,
                canvasBg: NSColor(srgbRed: 0.11, green: 0.115, blue: 0.13, alpha: 1.0),
                gridColor: NSColor.white.withAlphaComponent(0.065),
                showGrid: theme.showGrid,
                rootFill: NSColor.controlAccentColor,
                rootText: .white,
                nodeFill: NSColor(srgbRed: 0.165, green: 0.17, blue: 0.195, alpha: 1.0),
                nodeText: NSColor(white: 0.94, alpha: 1.0),
                nodeBorder: NSColor.white.withAlphaComponent(0.14),
                branchPalette: palette.isEmpty ? fallbackPalette : palette,
                defaultShape: theme.defaultShape,
                defaultBranchStyle: theme.defaultBranchStyle
            )
        }

        return ResolvedThemeColors(
            isDark: theme.isDarkAppearance,
            canvasBg: NSColor(hex: theme.canvasBgHex) ?? NSColor(srgbRed: 0.972, green: 0.975, blue: 0.985, alpha: 1.0),
            gridColor: (NSColor(hex: theme.gridColorHex) ?? .black).withAlphaComponent(theme.isDarkAppearance ? 0.08 : 0.075),
            showGrid: theme.showGrid,
            rootFill: theme.isAdaptive ? NSColor.controlAccentColor : (NSColor(hex: theme.rootFillHex) ?? NSColor.controlAccentColor),
            rootText: NSColor(hex: theme.rootTextHex) ?? .white,
            nodeFill: NSColor(hex: theme.nodeFillHex) ?? .white,
            nodeText: NSColor(hex: theme.nodeTextHex) ?? NSColor(white: 0.12, alpha: 1.0),
            nodeBorder: NSColor(hex: theme.nodeBorderHex) ?? NSColor.black.withAlphaComponent(0.12),
            branchPalette: palette.isEmpty ? fallbackPalette : palette,
            defaultShape: theme.defaultShape,
            defaultBranchStyle: theme.defaultBranchStyle
        )
    }
}

// MARK: - Palette & Custom Theme Store

enum MapPalette {
    static let branchNSColors: [NSColor] = [
        NSColor(srgbRed: 0.34, green: 0.38, blue: 0.88, alpha: 1.0), // Indigo
        NSColor(srgbRed: 0.08, green: 0.62, blue: 0.64, alpha: 1.0), // Teal
        NSColor(srgbRed: 0.86, green: 0.56, blue: 0.08, alpha: 1.0), // Amber
        NSColor(srgbRed: 0.88, green: 0.34, blue: 0.32, alpha: 1.0), // Coral
        NSColor(srgbRed: 0.58, green: 0.34, blue: 0.82, alpha: 1.0), // Purple
        NSColor(srgbRed: 0.14, green: 0.64, blue: 0.42, alpha: 1.0)  // Emerald
    ]

    static let branchSwiftUIColors: [Color] = branchNSColors.map { Color(nsColor: $0) }

    static let quickSwatchHexes: [String] = [
        "#4F46E5", "#149EA3", "#DB8F14", "#E05752", "#9457D1", "#24A36B",
        "#2563EB", "#DC2626", "#1F2937", "#FFFFFF", "#FEF3C7", "#DBEAFE"
    ]

    static func nsColor(for index: Int) -> NSColor {
        let count = branchNSColors.count
        return branchNSColors[((index % count) + count) % count]
    }

    static func swiftUIColor(for index: Int) -> Color {
        let count = branchSwiftUIColors.count
        return branchSwiftUIColors[((index % count) + count) % count]
    }
}

@MainActor
@Observable
final class ThemeStore {
    static let shared = ThemeStore()
    private static let key = "PilotMap.CustomThemes"

    var customThemes: [MapTheme] = []

    var allThemes: [MapTheme] {
        MapTheme.presets + customThemes
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([MapTheme].self, from: data) {
            customThemes = decoded
        }
    }

    func saveCustomTheme(_ theme: MapTheme) {
        if let idx = customThemes.firstIndex(where: { $0.id == theme.id }) {
            customThemes[idx] = theme
        } else {
            customThemes.append(theme)
        }
        persist()
    }

    func deleteCustomTheme(id: String) {
        customThemes.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(customThemes) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

// MARK: - Geometry Bridges

extension Point2D {
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
    init(_ pt: CGPoint) { self.init(x: Double(pt.x), y: Double(pt.y)) }
}

extension Size2D {
    var cgSize: CGSize { CGSize(width: width, height: height) }
    init(_ sz: CGSize) { self.init(width: Double(sz.width), height: Double(sz.height)) }
}

extension Rect2D {
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    init(_ r: CGRect) { self.init(x: Double(r.origin.x), y: Double(r.origin.y), width: Double(r.size.width), height: Double(r.size.height)) }
}
