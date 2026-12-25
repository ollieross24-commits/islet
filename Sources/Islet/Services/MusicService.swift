import AppKit
import Combine
import CoreImage
import NotchCore

/// Reads and controls whatever app the Mac says is playing.
@MainActor
final class MusicService: ObservableObject {
    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var artwork: NSImage?
    /// The artwork blurred into a colour wash.
    @Published private(set) var backdrop: NSImage?
    /// The artwork's strongest colour, bright on dark and deep on light.
    @Published private(set) var tint = NSColor.islandPlain
    let songChanged = PassthroughSubject<NowPlayingTrack, Never>()

    enum Command: String {
        case toggle = "2", next = "4", previous = "5"
    }

    private let commands = DispatchQueue(label: "islet.music.commands")
    private var process: Process?
    private var stream = NowPlayingStream()
    private var isStopping = false
    private var retryDelay = 1.0
    private var artworkSource: String?

    private var script: String? { Bundle.main.path(forResource: "mediaremote-adapter", ofType: "pl") }
    private var framework: String? {
        Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework").path
    }

    var sourceName: String {
        guard let id = track?.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return "" }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    var sourceIcon: NSImage? {
        guard let id = track?.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    func start() {
        guard process == nil, let script, let framework else { return }
        isStopping = false
        stream.reset()
        let task = Process(), output = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [script, framework, "stream", "--micros", "--debounce=60"]
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            onMain { self?.receive(data) }
        }
        task.terminationHandler = { [weak self] _ in onMain { self?.ended() } }
        do {
            try task.run()
            process = task
        } catch {
            ended()
        }
    }

    func stop() {
        isStopping = true
        process?.terminate()
        process = nil
    }

    private func ended() {
        process = nil
        guard !isStopping else { return }
        update(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + retryDelay) { [weak self] in onMain { self?.start() } }
        retryDelay = min(60, retryDelay * 2)
    }

    private func receive(_ data: Data) {
        guard let update = stream.feed(data) else { return }
        retryDelay = 1
        self.update(update)
    }

    private func update(_ new: NowPlayingTrack?) {
        let isNewSong = new != nil && new?.identity != track?.identity
        if new?.artworkBase64 != artworkSource || isNewSong {
            artworkSource = new?.artworkBase64
            let image = new?.artworkBase64
                .flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
                .flatMap { NSImage(data: $0) }
            artwork = image
            backdrop = image?.colorWash
            tint = image?.vividColor ?? .islandPlain
        }
        track = new
        if isNewSong, let new { songChanged.send(new) }
    }

    /// Fills in made-up content for screenshots.
    func loadDemo(_ track: NowPlayingTrack?, artwork: NSImage?) {
        self.track = track
        self.artwork = artwork
        backdrop = artwork?.colorWash
        tint = artwork?.vividColor ?? .islandPlain
    }

    func send(_ command: Command) {
        if command == .toggle, var now = track {
            // Respond at once; the real state follows a moment later.
            now.elapsed = now.position(at: Date())
            now.timestamp = Date()
            now.isPlaying.toggle()
            track = now
        }
        run(["send", command.rawValue])
    }

    func seek(to seconds: Double) {
        track?.elapsed = seconds
        track?.timestamp = Date()
        run(["seek", String(Int(seconds * 1_000_000))])
    }

    func toggleShuffle() {
        let mode = track?.shuffleMode == 1 ? 3 : 1
        track?.shuffleMode = mode
        run(["shuffle", String(mode)])
    }

    func cycleRepeat() {
        let mode = [1: 3, 3: 2, 2: 1][track?.repeatMode ?? 1] ?? 1
        track?.repeatMode = mode
        run(["repeat", String(mode)])
    }

    func openSource() {
        guard let id = track?.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func run(_ arguments: [String]) {
        guard let script, let framework else { return }
        commands.async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            task.arguments = [script, framework] + arguments
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            if (try? task.run()) != nil { task.waitUntilExit() }
        }
    }
}

extension NSColor {
    static let islandPlain = island(dark: .white, light: NSColor(white: 0.09, alpha: 1))
}

extension NSImage {
    /// A small, heavily blurred copy. It is stretched back up where it is shown.
    var colorWash: NSImage? {
        let side = 64
        guard let source = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let small = context.makeImage().map(CIImage.init(cgImage:)) else { return nil }
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 14)
        return CIContext().createCGImage(blurred, from: small.extent)
            .map { NSImage(cgImage: $0, size: NSSize(width: side, height: side)) }
    }

    /// The most colourful part of the picture, brightened to read on black and darkened to read on white.
    var vividColor: NSColor? {
        let side = 16
        guard let source = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var best: (score: CGFloat, hue: CGFloat, saturation: CGFloat, brightness: CGFloat)?
        for i in 0..<side * side {
            let color = NSColor(srgbRed: CGFloat(pixels[i * 4]) / 255, green: CGFloat(pixels[i * 4 + 1]) / 255,
                                blue: CGFloat(pixels[i * 4 + 2]) / 255, alpha: 1)
            let score = color.saturationComponent * color.brightnessComponent
            if score > best?.score ?? -1 {
                best = (score, color.hueComponent, color.saturationComponent, color.brightnessComponent)
            }
        }
        guard let best, best.score > 0.12 else { return .islandPlain }
        return .island(dark: NSColor(hue: best.hue, saturation: min(best.saturation, 0.72), brightness: max(best.brightness, 0.92), alpha: 1),
                       light: NSColor(hue: best.hue, saturation: max(best.saturation, 0.8), brightness: min(best.brightness, 0.58), alpha: 1))
    }
}
