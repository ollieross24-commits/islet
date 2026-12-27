import SwiftUI
import NotchCore

/// The notch's shape: concave flares at the top edge, rounded corners at the bottom.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    /// True when `rect` includes the flares and the lip, for effects that may not draw outside their frame.
    var includesFlares = false
    /// How far the surface runs on past the screen's top edge, so the glass has no bright rim there.
    static let lip: CGFloat = 4

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { (top, bottom) = (newValue.first, newValue.second) }
    }

    /// `rect` is the body; the flares reach `top` points past it on both sides.
    func path(in frame: CGRect) -> Path {
        let lip = includesFlares ? Self.lip : 0
        let body = frame.insetBy(dx: includesFlares ? top : 0, dy: 0)
        let rect = CGRect(x: body.minX, y: body.minY + lip, width: body.width, height: body.height - lip)
        let bottom = min(self.bottom, rect.height / 2, rect.width / 2)
        // Control points that approximate Apple's continuous corners better than a plain arc.
        let k: CGFloat = 0.34
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - top, y: rect.minY - lip))
        path.addLine(to: CGPoint(x: rect.minX - top, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + top), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - bottom))
        path.addCurve(to: CGPoint(x: rect.minX + bottom, y: rect.maxY),
                      control1: CGPoint(x: rect.minX, y: rect.maxY - bottom * k),
                      control2: CGPoint(x: rect.minX + bottom * k, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - bottom, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - bottom),
                      control1: CGPoint(x: rect.maxX - bottom * k, y: rect.maxY),
                      control2: CGPoint(x: rect.maxX, y: rect.maxY - bottom * k))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + top))
        path.addQuadCurve(to: CGPoint(x: rect.maxX + top, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX + top, y: rect.minY - lip))
        path.closeSubpath()
        return path
    }
}

/// Bars that follow the music.
struct WaveView: View {
    var isPlaying: Bool
    var tint: Color
    /// Fills the whole width with thin bars instead of drawing the five of the mark.
    var isWide = false
    var spacing: CGFloat = 2.2
    @State private var isSettled = true

    var body: some View {
        let levels = Services.shared.audio.levels
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isSettled && !isPlaying)) { timeline in
            Canvas { context, size in
                // An odd number of bars, so one sits in the middle.
                let bars = isWide ? max(5, Int((size.width + spacing) / (2.2 + spacing) - 1) / 2 * 2 + 1) : 5
                let width = (size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars)
                let time = timeline.date.timeIntervalSinceReferenceDate
                let bands = !isPlaying ? Array(repeating: 0, count: 6)
                    : levels.hasHeardSound ? levels.all : (0..<6).map { SimulatedWave.level(bar: $0, time: time) }
                for bar in 0..<bars {
                    // Put the bass in the middle so the shape reads as a waveform.
                    let level = isWide ? WideWave.level(bar: bar, of: bars, bands: bands, time: time) : bands[[2, 0, 1, 3, 4][bar]]
                    let height = max(width, CGFloat(level) * size.height)
                    let rect = CGRect(x: CGFloat(bar) * (width + spacing), y: (size.height - height) / 2, width: width, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(isWide ? tint.opacity(0.75 + 0.25 * Double(level)) : tint))
                }
            }
        }
        .opacity(isPlaying ? 1 : 0.5)
        .task(id: isPlaying) {
            if isPlaying { isSettled = false } else {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { isSettled = true }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The app's mark: the same five bars, standing still.
struct WaveMark: View {
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: geometry.size.width * 0.12) {
                ForEach(Array([0.45, 0.85, 0.6, 1, 0.4].enumerated()), id: \.offset) { _, level in
                    Capsule().frame(height: geometry.size.height * level)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    /// The radius of the surface around it, minus the gap between them.
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Ink.fill
                    Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Ink.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Shrinks on press and brightens on hover.
struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 15
    /// Side of the area that reacts to the pointer.
    var target: CGFloat = 28
    var isActive = true
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isActive ? Ink.primary : Ink.muted)
                .frame(width: target, height: target)
                .background(Circle().fill(Ink.fill.opacity(isHovered ? 1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering in withAnimation(Motion.feedback) { isHovered = hovering } }
        .accessibilityLabel(label)
        .help(label)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Motion.feedback, value: configuration.isPressed)
    }
}

struct Scrubber: View {
    @ObservedObject var music = Services.shared.music
    var tint: Color
    @State private var dragged: Double?
    @State private var isHovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
            let track = music.track
            let duration = track?.duration ?? 0
            let progress = dragged ?? track?.progress(at: timeline.date) ?? 0
            HStack(spacing: 8) {
                Text(Clock.string(dragged.map { $0 * duration } ?? track?.position(at: timeline.date) ?? 0))
                    .frame(width: 34, alignment: .leading)
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.track)
                        Capsule().fill(tint).frame(width: max(4, geometry.size.width * progress))
                            .animation(dragged == nil ? .linear(duration: 0.5) : nil, value: progress)
                    }
                    .frame(height: isHovered || dragged != nil ? 6 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragged = min(1, max(0, $0.location.x / geometry.size.width)) }
                        .onEnded { _ in
                            if let dragged, duration > 0 { music.seek(to: dragged * duration) }
                            dragged = nil
                        })
                }
                .onHover { hovering in withAnimation(Motion.feedback) { isHovered = hovering } }
                Text(duration > 0 ? "-" + Clock.string(duration - (dragged.map { $0 * duration } ?? track?.position(at: timeline.date) ?? 0)) : "Live")
                    .frame(width: 38, alignment: .trailing)
            }
            .font(.islandCaption.monospacedDigit())
            .foregroundStyle(Ink.secondary)
        }
        .frame(height: 14)
        .disabled((music.track?.duration ?? 0) == 0)
    }
}

/// The current line of the song, sliding up as it changes.
struct LyricLine: View {
    @ObservedObject var music = Services.shared.music
    @ObservedObject var lyrics = Services.shared.lyrics

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            // Slightly early, so the line is there when it is sung.
            let line = music.track.flatMap { lyrics.lyrics?.text(at: $0.position(at: timeline.date) + 0.25) }
            ZStack {
                if let line {
                    Text(line)
                        .font(.islandLabel)
                        .foregroundStyle(Ink.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .id(line)
                        .transition(Motion.isReduced ? AnyTransition.opacity
                            : AnyTransition.asymmetric(insertion: .move(edge: .bottom), removal: .move(edge: .top)).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Motion.change, value: line)
        }
        .frame(height: 20)
        .clipped()
    }
}

struct BlurFade: ViewModifier {
    let isActive: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: isActive ? 10 : 0)
            .scaleEffect(isActive && !Motion.isReduced ? 0.96 : 1, anchor: .top)
            .opacity(isActive ? 0 : 1)
    }
}

extension AnyTransition {
    /// Pulls out of the notch's right end like a drop, and is swallowed again. The glass stretches between the two.
    static var drop: AnyTransition {
        Motion.isReduced ? .opacity : .offset(x: -64).combined(with: .scale(scale: 0.5)).combined(with: .opacity)
    }
    static var notch: AnyTransition { .modifier(active: BlurFade(isActive: true), identity: BlurFade(isActive: false)) }
}
