import AppKit
import SwiftUI

/// The three text strengths and two fills everything on black is drawn with.
/// The only other colour is the tint taken from the album art, plus orange for the timer.
enum Ink {
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.64)
    static let muted = Color.white.opacity(0.5)
    static let track = Color.white.opacity(0.18)
    static let fill = Color.white.opacity(0.14)
    static let fillHover = Color.white.opacity(0.22)
    static let hairline = Color.white.opacity(0.1)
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
