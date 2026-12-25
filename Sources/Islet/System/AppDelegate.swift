import AppKit
import SwiftUI

/// Everything the views read from. Created once.
@MainActor
final class Services {
    static let shared = Services()

    let settings = Settings()
    let notch = NotchModel()
    let audio = AudioTap()
    let music = MusicService()
    let lyrics = LyricsService()
    let system = SystemEvents()
    let battery = BatteryService()
    let calendar = CalendarService()
    let weather = WeatherService()
    let shelf = ShelfService()
    let clipboard = ClipboardService()
    let stats = StatsService()
    let timer = TimerService()
    let awake = AwakeService()
    let updates = UpdateService()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var controller: NotchController?
    private var lockScreen: LockScreenController?
    private var statusItem: NSStatusItem?
    private var updateItem: NSMenuItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let services = Services.shared
        if services.updates.adoptSignature() { return }
        controller = NotchController(services: services)
        lockScreen = LockScreenController(services: services)
        services.music.start()
        services.system.start()
        services.battery.start()
        services.calendar.start()
        services.weather.start()
        services.notch.openSettings = { [weak self] in self?.showSettings() }
        services.notch.previewLockScreen = { [weak self] in self?.lockScreen?.preview() }
        addStatusItem()
        services.updates.isBusy = { [weak self] in
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            return services.notch.isOpen || services.notch.hud != nil || services.timer.endDate != nil || services.awake.isOn
                || self?.settingsWindow?.isVisible == true || session?["CGSSessionScreenIsLocked"] as? Bool == true
        }
        services.updates.start()
        if !services.settings.welcomed {
            services.settings.welcomed = true
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Services.shared.music.stop()
        Services.shared.audio.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    private func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.tophalf.filled", accessibilityDescription: "Islet")
            ?? NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Islet")
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Preview lock screen player", action: #selector(previewLock), keyEquivalent: "").target = self
        let update = menu.addItem(withTitle: "Check for updates", action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        updateItem = update
        menu.delegate = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Islet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func previewLock() { lockScreen?.preview() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if case .ready = Services.shared.updates.status { updateItem?.title = "Update Islet now" } else { updateItem?.title = "Check for updates" }
    }

    @objc private func checkForUpdates() {
        if case .ready = Services.shared.updates.status {
            Services.shared.updates.install()
            return
        }
        showSettings()
        Services.shared.updates.check()
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "Islet"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
