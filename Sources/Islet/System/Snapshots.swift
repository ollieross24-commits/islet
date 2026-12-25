import AppKit
import SwiftUI
import NotchCore

/// Draws the app icon and pictures of every state, so the look can be checked without using the app.
@MainActor
enum Snapshots {
    static func renderIcon(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
                let renderer = ImageRenderer(content: IconView().frame(width: CGFloat(size), height: CGFloat(size)))
                renderer.scale = CGFloat(scale)
                write(renderer.cgImage, to: folder.appendingPathComponent(name))
            }
        }
    }

    /// Draws the solid look. Liquid Glass is made by the window server, so only a real screenshot shows it.
    static func renderStates(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let services = Services.shared, model = services.notch
        let look = services.settings.look
        services.settings.look = .solid
        defer { services.settings.look = look }
        services.music.loadDemo(NowPlayingTrack(title: "Midnight Harbour", artist: "The Paper Lanterns", album: "Tides",
                                                bundleID: "com.apple.Music", isPlaying: true, duration: 214, elapsed: 83),
                                artwork: demoArtwork())
        services.battery.loadDemo()
        services.weather.loadDemo()
        services.stats.loadDemo()
        let now = Date()
        services.calendar.loadDemo([
            CalendarItem(id: "1", title: "Design review", start: now.addingTimeInterval(2_400), end: now.addingTimeInterval(6_000),
                         isAllDay: false, color: CGColor(red: 1, green: 0.42, blue: 0.35, alpha: 1)),
            CalendarItem(id: "2", title: "Dinner with Sam", start: now.addingTimeInterval(12_000), end: now.addingTimeInterval(16_000),
                         isAllDay: false, color: CGColor(red: 0.35, green: 0.68, blue: 1, alpha: 1)),
        ])

        capture("1-idle", folder)
        model.hasLiveActivity = true
        capture("2-music-closed", folder)
        let demo = services.music.track, art = services.music.artwork
        services.music.loadDemo(NowPlayingTrack(title: "The Long Way Home From the Harbour at Night", artist: "The Paper Lanterns",
                                                isPlaying: true, duration: 214), artwork: art)
        capture("15-long-title-closed", folder)
        services.music.loadDemo(demo, artwork: art)
        let showsTitle = services.settings.titleInNotch
        services.settings.titleInNotch = false
        capture("16-wave-only-closed", folder)
        services.settings.titleInNotch = showsTitle
        services.timer.start(minutes: 15)
        capture("17-music-and-timer-closed", folder)
        services.music.loadDemo(nil, artwork: nil)
        model.layout.hasMusic = false
        capture("18-timer-closed", folder)
        services.timer.cancel()
        services.music.loadDemo(demo, artwork: art)
        model.layout.hasMusic = true
        model.peek(for: 600)
        capture("3-new-song", folder)
        model.show(HUD(symbol: "speaker.wave.2.fill", title: "Volume", value: 0.56), for: 600)
        capture("4-volume", folder)
        model.show(HUD(symbol: "airpodspro", title: "AirPods Pro", value: nil, detail: "Connected"), for: 600)
        capture("5-headphones", folder)
        model.open(.home)
        capture("6-home", folder)
        services.lyrics.loadDemo(Lyrics(lines: [.init(time: 0, text: "Lights are drifting over the water")]))
        capture("7-home-lyrics", folder)
        model.open(.shelf)
        capture("8-shelf-empty", folder)
        services.shelf.loadDemo(["/System/Applications/Notes.app", "/etc/hosts", "/System/Library", "/System/Applications/Maps.app"]
            .map { URL(fileURLWithPath: $0) })
        capture("9-shelf", folder)
        model.open(.tools)
        capture("10-tools", folder)

        services.timer.start(minutes: 15)
        let keepsHistory = services.settings.clipboardHistory
        services.settings.clipboardHistory = true
        services.clipboard.loadDemo(["https://developer.apple.com/design", "Dinner at 6:30, the place by the harbour",
                                     "ffmpeg -i in.mov out.mp4"])
        capture("13-tools-active", folder)
        services.timer.cancel()
        services.settings.clipboardHistory = keepsHistory

        let lock = LockScreenModel()
        lock.isVisible = true
        capture("11-lock-screen", folder, size: CGSize(width: 760, height: 320), view: AnyView(LockScreenView(model: lock)))
        services.music.loadDemo(nil, artwork: nil)
        model.open(.home)
        capture("14-nothing-playing", folder)
        capture("12-settings", folder, size: CGSize(width: 460, height: 640), view: AnyView(SettingsView()))
    }

    private static func capture(_ name: String, _ folder: URL, size: CGSize = CGSize(width: 760, height: 320), view: AnyView? = nil) {
        let content = ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.36, green: 0.5, blue: 0.72), Color(red: 0.86, green: 0.62, blue: 0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            view ?? AnyView(NotchView())
        }
        .frame(width: size.width, height: size.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: content)
        window.contentView = host
        window.orderFrontRegardless()
        // Springs need time to settle.
        RunLoop.main.run(until: Date().addingTimeInterval(1.4))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        window.orderOut(nil)
    }

    private static func write(_ image: CGImage?, to url: URL) {
        guard let image else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func demoArtwork() -> NSImage {
        let art = ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.12, blue: 0.35), Color(red: 0.95, green: 0.42, blue: 0.4)],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(red: 1, green: 0.8, blue: 0.5)).frame(width: 110).offset(y: 30)
            Rectangle().fill(Color(red: 0.06, green: 0.09, blue: 0.24)).frame(height: 90).offset(y: 105)
        }
        .frame(width: 300, height: 300).clipped()
        let renderer = ImageRenderer(content: art)
        return renderer.nsImage ?? NSImage(size: NSSize(width: 300, height: 300))
    }
}

private struct IconView: View {
    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width, tile = side * 0.82
            ZStack(alignment: .top) {
                Color(red: 0.93, green: 0.42, blue: 0.29)
                NotchShape(top: tile * 0.05, bottom: tile * 0.14).fill(.black).frame(width: tile * 0.66, height: tile * 0.36)
                WaveMark().foregroundStyle(.white).frame(width: tile * 0.32, height: tile * 0.2)
                    .frame(height: tile * 0.36)
            }
            .frame(width: tile, height: tile)
            .clipShape(RoundedRectangle(cornerRadius: tile * 0.225, style: .continuous))
            .frame(width: side, height: side)
        }
    }
}
