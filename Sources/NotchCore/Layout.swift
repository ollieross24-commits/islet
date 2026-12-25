import Foundation

public enum NotchPresentation: Equatable {
    case idle, live, peek, hud, open
}

/// Sizes of the black shape in each state, in points.
public struct NotchLayout: Equatable {
    public var closedHeight: Double
    public var idleWidth: Double
    /// Music needs room for the song and its wave. A timer alone does not.
    public var hasMusic: Bool

    /// Room kept around the shape for its shadow and spring overshoot.
    public static let canvas = (width: 760.0, height: 320.0)

    public init(closedHeight: Double, idleWidth: Double, hasMusic: Bool = true) {
        self.closedHeight = closedHeight
        self.idleWidth = idleWidth
        self.hasMusic = hasMusic
    }

    public func size(_ presentation: NotchPresentation) -> (width: Double, height: Double) {
        switch presentation {
        case .idle: return (idleWidth, closedHeight)
        case .live: return (idleWidth + (hasMusic ? 130 : 0), closedHeight)
        case .peek: return (max(340, idleWidth + 130), closedHeight + 46)
        case .hud: return (max(310, idleWidth + 92), closedHeight + 30)
        case .open: return (640, closedHeight + 186)
        }
    }

    /// Concave flare where the shape meets the top of the screen, and the bottom corner radius.
    public func radii(_ presentation: NotchPresentation) -> (top: Double, bottom: Double) {
        switch presentation {
        case .idle, .live: return (6, min(11, closedHeight / 2))
        case .peek, .hud: return (9, 20)
        case .open: return (14, 30)
        }
    }

    /// The menu bar's height, or a sane default when it is hidden.
    public static func closedHeight(screenTop: Double, visibleTop: Double) -> Double {
        let bar = screenTop - visibleTop
        return bar >= 20 && bar <= 50 ? bar : 24
    }
}

public enum Clock {
    /// 3:07, or 1:02:09 past the hour.
    public static func string(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(max(0, seconds))
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
