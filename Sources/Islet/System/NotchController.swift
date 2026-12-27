import AppKit
import Combine
import SwiftUI
import NotchCore

/// A borderless panel that may sit over the menu bar.
final class NotchPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Glass goes flat and foggy in windows that aren't in use, which this one never is. Private AppKit
    // hooks: if Apple renames them, the glass only looks duller again.
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
    @objc func _hasKeyAppearance() -> Bool { true }
    // AppKit would otherwise push the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Lets buttons react to the first click even though the panel never takes focus.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchController {
    private let services: Services
    private let model: NotchModel
    private let panel: NotchPanel
    private var monitors: [Any] = []
    private var subscriptions: Set<AnyCancellable> = []
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var isInside = false
    private var swipe: CGFloat = 0

    init(services: Services) {
        self.services = services
        model = services.notch
        panel = NotchPanel(size: NSSize(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height))
        panel.contentView = FirstClickHostingView(rootView: NotchView())
        panel.ignoresMouseEvents = true
        place()
        panel.orderFrontRegardless()
        observe()
        trackMouse()
        updateFullScreen()
    }

    /// The screen that owns the menu bar.
    private var screen: NSScreen? { NSScreen.screens.first }

    private func place() {
        guard let screen else { return }
        model.layout = NotchLayout(
            closedHeight: NotchLayout.closedHeight(screenTop: screen.frame.maxY, visibleTop: screen.visibleFrame.maxY),
            idleWidth: services.settings.idleWidth, hasMusic: model.layout.hasMusic)
        let size = NSSize(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height)
        panel.setFrame(NSRect(x: (screen.frame.midX - size.width / 2).rounded(),
                              y: screen.frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
    }

    private func observe() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in onMain { self?.place() } }
            .store(in: &subscriptions)

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .merge(with: workspace.publisher(for: NSWorkspace.didActivateApplicationNotification))
            // Full screen windows finish resizing after the notification.
            .delay(for: .milliseconds(350), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in onMain { self?.updateFullScreen() } }
            .store(in: &subscriptions)

        services.settings.objectWillChange
            .debounce(for: .milliseconds(30), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                onMain {
                    guard let self else { return }
                    withAnimation(NotchModel.closeSpring) { self.model.layout.idleWidth = self.services.settings.idleWidth }
                    self.updateFullScreen()
                    self.updateServices()
                }
            }
            .store(in: &subscriptions)

        services.music.$track.combineLatest(services.timer.$endDate)
            .debounce(for: .milliseconds(20), scheduler: DispatchQueue.main)
            .sink { [weak self] _, _ in onMain { self?.updateLiveActivity() } }
            .store(in: &subscriptions)

        services.music.songChanged
            .sink { [weak self] track in
                onMain {
                    guard let self else { return }
                    if self.services.settings.lyrics { self.services.lyrics.load(track) }
                    if self.services.settings.songPeek, track.isPlaying, !self.model.isOpen { self.model.peek() }
                }
            }
            .store(in: &subscriptions)

        model.$isOpen.combineLatest(model.$tab)
            .sink { [weak self] isOpen, tab in
                onMain { self?.services.stats.setRunning(isOpen && tab == .tools) }
            }
            .store(in: &subscriptions)
        updateServices()
    }

    private func updateServices() {
        if NSApp.appearance != services.settings.mode.appearance { NSApp.appearance = services.settings.mode.appearance }
        services.clipboard.setRunning(services.settings.clipboardHistory)
        services.system.setReplacesSystemHUD(services.settings.replaceSystemHUD)
        if services.settings.lyrics, let track = services.music.track { services.lyrics.load(track) }
        if !services.settings.lyrics { services.lyrics.clear() }
        updateLiveActivity()
    }

    private func updateLiveActivity() {
        let playing = services.music.track?.isPlaying == true
        let hasMusic = services.music.track != nil
        if model.layout.hasMusic != hasMusic { withAnimation(NotchModel.closeSpring) { model.layout.hasMusic = hasMusic } }
        // Give a paused song a moment before the notch shrinks, so skipping tracks does not flicker.
        if playing || services.timer.endDate != nil {
            withAnimation(NotchModel.openSpring) { model.hasLiveActivity = true }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                onMain {
                    guard let self, self.services.music.track?.isPlaying != true, self.services.timer.endDate == nil else { return }
                    withAnimation(NotchModel.closeSpring) { self.model.hasLiveActivity = false }
                }
            }
        }
        services.audio.setRunning(playing && services.settings.liveWaves)
    }

    // MARK: Full screen

    private func updateFullScreen() {
        let hidden = services.settings.hideInFullScreen && isFullScreenAppInFront()
        guard hidden != model.isHidden else { return }
        withAnimation(NotchModel.closeSpring) { model.isHidden = hidden }
        if hidden { model.close() }
    }

    private func isFullScreenAppInFront() -> Bool {
        guard let screen, let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != "com.apple.finder",
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        return windows.contains { window in
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == front.processIdentifier,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return rect.origin == .zero && rect.size == screen.frame.size
        }
    }

    // MARK: Mouse

    private func trackMouse() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            let type = event.type
            onMain { self?.mouse(type) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events.union(.scrollWheel), handler: { [weak self] event in
            let type = event.type
            let scroll = type == .scrollWheel ? (event.scrollingDeltaX, event.phase) : nil
            let inPanel = event.window is NotchPanel
            onMain {
                if let scroll {
                    if inPanel { self?.scroll(scroll.0, phase: scroll.1) }
                } else {
                    self?.mouse(type)
                }
            }
            return event
        }) { monitors.append(local) }
    }

    private func hotRect() -> NSRect {
        let size = model.layout.size(model.presentation)
        let margin: CGFloat = model.isOpen ? 12 : 0
        // Two extra points on top, because the cursor stops exactly on the screen's edge.
        return NSRect(x: panel.frame.midX - size.width / 2 - margin, y: panel.frame.maxY - size.height - margin,
                      width: size.width + margin * 2, height: size.height + margin + 2)
    }

    private func mouse(_ type: NSEvent.EventType) {
        guard !model.isHidden else {
            panel.ignoresMouseEvents = true
            return
        }
        let location = NSEvent.mouseLocation
        let inside = hotRect().contains(location)

        if type == .leftMouseDown { dragChangeCount = NSPasteboard(name: .drag).changeCount }
        if type == .leftMouseDragged, isDraggingFiles {
            // Open early, so there is a big target by the time the file gets there.
            if hotRect().insetBy(dx: -60, dy: -50).contains(location) {
                panel.ignoresMouseEvents = false
                closeWork?.cancel()
                closeWork = nil
                model.open(.shelf)
                isInside = true
            } else if model.isOpen {
                scheduleClose()
            }
            return
        }

        panel.ignoresMouseEvents = !inside
        if type == .leftMouseDown, inside, !model.isOpen { return model.open() }
        if type == .leftMouseDragged { return }
        if inside {
            closeWork?.cancel()
            closeWork = nil
            if !isInside, !model.isOpen, services.settings.openOnHover { scheduleOpen() }
        } else {
            openWork?.cancel()
            openWork = nil
            if model.isOpen, NSEvent.pressedMouseButtons == 0 { scheduleClose() }
        }
        isInside = inside
    }

    private var isDraggingFiles: Bool {
        let board = NSPasteboard(name: .drag)
        return board.changeCount != dragChangeCount && board.types?.contains(.fileURL) == true
    }

    private func scheduleOpen() {
        openWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            onMain {
                guard let self, self.hotRect().contains(NSEvent.mouseLocation) else { return }
                self.model.open()
            }
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func scheduleClose() {
        guard closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            onMain {
                guard let self else { return }
                self.closeWork = nil
                guard !self.hotRect().contains(NSEvent.mouseLocation) else { return }
                self.model.close()
                self.panel.ignoresMouseEvents = true
                self.isInside = false
            }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
    }

    /// A two finger swipe moves between tabs.
    private func scroll(_ delta: CGFloat, phase: NSEvent.Phase) {
        if phase == .began { swipe = 0 }
        guard model.isOpen, phase == .began || phase == .changed, swipe.isFinite else { return }
        swipe += delta
        guard abs(swipe) > 50, let index = NotchTab.allCases.firstIndex(of: model.tab) else { return }
        let next = index + (swipe < 0 ? 1 : -1)
        swipe = .infinity // One tab per swipe.
        if NotchTab.allCases.indices.contains(next) {
            model.open(NotchTab.allCases[next])
            model.haptic()
        }
    }
}
