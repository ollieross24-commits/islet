import AppKit
import SwiftUI

/// What the notch is made of.
enum Look: String, CaseIterable {
    case automatic, glass, solid

    static var hasGlass: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    /// Automatic is Liquid Glass unless the Mac is set to reduce transparency. How clear or tinted
    /// the glass is comes from System Settings by itself.
    func isGlass(reduceTransparency: Bool) -> Bool {
        guard Self.hasGlass else { return false }
        switch self {
        case .automatic: return !reduceTransparency
        case .glass: return true
        case .solid: return false
        }
    }
}

enum Mode: String, CaseIterable {
    case system, light, dark

    /// `nil` follows System Settings, including its automatic switch at sunset.
    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

extension NSColor {
    static func island(dark: NSColor, light: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

/// The text strengths and fills everything in the notch is drawn with, for dark and light.
/// The only other colour is the tint taken from the album art, plus the timer and battery states.
enum Ink {
    static let surface = dynamic(.black, .white)
    static let primary = dynamic(.white, NSColor(white: 0.09, alpha: 1))
    static let secondary = dynamic(NSColor(white: 1, alpha: 0.68), NSColor(white: 0, alpha: 0.66))
    static let muted = dynamic(NSColor(white: 1, alpha: 0.5), NSColor(white: 0, alpha: 0.55))
    static let track = dynamic(NSColor(white: 1, alpha: 0.18), NSColor(white: 0, alpha: 0.14))
    static let fill = dynamic(NSColor(white: 1, alpha: 0.14), NSColor(white: 0, alpha: 0.08))
    static let fillHover = dynamic(NSColor(white: 1, alpha: 0.22), NSColor(white: 0, alpha: 0.14))
    static let hairline = dynamic(NSColor(white: 1, alpha: 0.1), NSColor(white: 0, alpha: 0.12))
    static let timer = dynamic(.systemOrange, NSColor(srgbRed: 0.74, green: 0.34, blue: 0, alpha: 1))
    static let good = dynamic(.systemGreen, NSColor(srgbRed: 0.08, green: 0.5, blue: 0.2, alpha: 1))
    static let alert = dynamic(.systemRed, NSColor(srgbRed: 0.8, green: 0.13, blue: 0.13, alpha: 1))

    private static func dynamic(_ dark: NSColor, _ light: NSColor) -> Color { Color(nsColor: .island(dark: dark, light: light)) }
}

/// Lets neighbouring pieces of glass share what they bend, and flow into each other as they move.
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Puts a view on Liquid Glass or on a solid surface, whichever the settings and the Mac ask for.
struct IslandSurface<Outline: Shape>: ViewModifier {
    let shape: Outline
    var solid = Ink.surface
    var shadow = 0.0
    @ObservedObject private var settings = Services.shared.settings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    init(_ shape: Outline, solid: Color = Ink.surface, shadow: Double = 0) {
        self.shape = shape
        self.solid = solid
        self.shadow = shadow
    }

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), settings.look.isGlass(reduceTransparency: reduceTransparency) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background {
                    shape.fill(solid)
                        .shadow(color: .black.opacity(shadow * (colorScheme == .dark ? 1 : 0.5)), radius: 16, y: 6)
                }
                // White on a pale window needs an edge. Black never does.
                .overlay { if colorScheme == .light { shape.stroke(Ink.hairline, lineWidth: 1).allowsHitTesting(false) } }
        }
    }
}

extension Font {
    /// Times, file names and other small print.
    static let islandCaption = Font.system(size: 11)
    static let islandBody = Font.system(size: 12)
    static let islandLabel = Font.system(size: 12, weight: .medium)
    static let islandTitle = Font.system(size: 15, weight: .semibold)
    static let islandFigure = Font.system(size: 28, weight: .medium).monospacedDigit()
}

/// The notch itself springs. Everything inside it eases.
enum Motion {
    static let feedback = Animation.easeOut(duration: 0.15)
    static let change = Animation.smooth(duration: 0.35)

    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
