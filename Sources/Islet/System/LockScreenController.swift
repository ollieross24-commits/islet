import AppKit
import SwiftUI

@MainActor
final class LockScreenModel: ObservableObject {
    @Published var isVisible = false
}

@MainActor
final class LockScreenController {
    private let services: Services
    private let model = LockScreenModel()
    private var window: NotchPanel?
    private var observers: [NSObjectProtocol] = []
    private var isLocked = false

    init(services: Services) {
        self.services = services
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            onMain {
                self?.isLocked = true
                if self?.services.settings.lockScreen == true { self?.show(aboveLock: true) }
            }
        })
        observers.append(center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            onMain {
                self?.isLocked = false
                self?.hide()
            }
        })
    }

    /// Shows the card on the desktop for a few seconds.
    func preview() {
        show(aboveLock: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            onMain { if self?.isLocked == false { self?.hide() } }
        }
    }

    private func show(aboveLock: Bool) {
        guard let screen = NSScreen.screens.first else { return }
        window?.orderOut(nil)
        let size = NSSize(width: 420, height: 270)
        let panel = NotchPanel(size: size)
        panel.contentView = FirstClickHostingView(rootView: LockScreenView(model: model))
        panel.level = .screenSaver
        // Clear of the password field at the bottom and the clock at the top.
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + screen.frame.height * 0.24,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        if aboveLock { LockScreenSpace.shared.add(panel) }
        window = panel
        withAnimation(.spring(response: 0.6, dampingFraction: 0.82).delay(0.15)) { model.isVisible = true }
    }

    private func hide() {
        withAnimation(.easeOut(duration: 0.22)) { model.isVisible = false }
        let closing = window
        window = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { onMain { closing?.orderOut(nil) } }
    }
}
