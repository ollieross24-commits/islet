import SwiftUI
import NotchCore

enum NotchTab: String, CaseIterable, Identifiable {
    case home, shelf, tools
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .shelf: return "tray.fill"
        case .tools: return "square.grid.2x2.fill"
        }
    }
}

struct HUD: Equatable {
    var symbol: String
    var title: String
    /// 0 to 1 draws a bar; nil shows `detail` instead.
    var value: Double?
    var detail = ""
    /// `nil` is plain text colour.
    var tint: Color?
}

@MainActor
final class NotchModel: ObservableObject {
    @Published var layout = NotchLayout(closedHeight: 24, idleWidth: 190)
    @Published private(set) var isOpen = false
    @Published private(set) var hud: HUD?
    @Published private(set) var isPeeking = false
    @Published var hasLiveActivity = false
    @Published var tab: NotchTab = .home
    @Published var isDropTarget = false
    @Published var isHidden = false

    var openSettings: () -> Void = {}
    var previewLockScreen: () -> Void = {}

    static var openSpring: Animation { Motion.isReduced ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.82) }
    static var closeSpring: Animation { Motion.isReduced ? .easeOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.92) }

    private var hudWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?

    var presentation: NotchPresentation {
        if isOpen { return .open }
        if hud != nil { return .hud }
        if isPeeking { return .peek }
        return hasLiveActivity ? .live : .idle
    }

    func open(_ tab: NotchTab? = nil) {
        guard !isOpen else {
            if let tab, tab != self.tab { withAnimation(Self.closeSpring) { self.tab = tab } }
            return
        }
        if let tab { self.tab = tab }
        withAnimation(Self.openSpring) { isOpen = true }
        haptic()
    }

    func close() {
        guard isOpen else { return }
        withAnimation(Self.closeSpring) {
            isOpen = false
            isDropTarget = false
        }
    }

    func show(_ hud: HUD, for seconds: Double = 1.6) {
        withAnimation(Self.openSpring) { self.hud = hud }
        hudWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            onMain { withAnimation(Self.closeSpring) { self?.hud = nil } }
        }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func peek(for seconds: Double = 2.8) {
        withAnimation(Self.openSpring) { isPeeking = true }
        peekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            onMain { withAnimation(Self.closeSpring) { self?.isPeeking = false } }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func haptic() {
        guard Services.shared.settings.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
