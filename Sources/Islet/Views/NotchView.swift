import SwiftUI
import UniformTypeIdentifiers
import NotchCore

struct NotchView: View {
    @ObservedObject var model = Services.shared.notch
    @ObservedObject var settings = Services.shared.settings
    @Namespace private var namespace

    var body: some View {
        let showsDrop = model.presentation == .live && settings.clockInNotch
        GlassGroup(spacing: ClockDrop.gap) {
            ZStack(alignment: .top) {
                if showsDrop {
                    ClockDrop(height: model.layout.closedHeight - 4)
                        .fixedSize()
                        // Hangs off the notch's right end, whatever its own width is.
                        .frame(width: 0, alignment: .leading)
                        .offset(x: model.layout.size(.live).width / 2 + ClockDrop.gap, y: 2)
                        .transition(.drop)
                }
                notch
            }
        }
        .offset(y: model.isHidden ? -model.layout.size(model.presentation).height - 12 : 0)
        .frame(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height, alignment: .top)
    }

    @ViewBuilder
    private var notch: some View {
        let state = model.presentation
        let size = model.layout.size(state), radii = model.layout.radii(state)
        let shape = NotchShape(top: radii.top, bottom: radii.bottom)
        content(state)
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .padding(.horizontal, radii.top)
            .padding(.top, NotchShape.lip)
            .modifier(IslandSurface(NotchShape(top: radii.top, bottom: radii.bottom, includesFlares: true),
                                    shadow: state == .open ? 0.45 : 0))
            .padding(.horizontal, -radii.top)
            .padding(.top, -NotchShape.lip)
        .overlay {
            if model.isDropTarget {
                shape.stroke(Ink.muted, style: StrokeStyle(lineWidth: 2, dash: [6, 5])).padding(4)
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $model.isDropTarget) { providers in
            Services.shared.shelf.add(providers)
            return true
        }
    }

    @ViewBuilder
    private func content(_ state: NotchPresentation) -> some View {
        switch state {
        case .idle:
            RestingView().transition(.notch)
        case .live:
            LiveView(namespace: namespace).transition(.notch)
        case .peek:
            PeekView(namespace: namespace).transition(.notch)
        case .hud:
            if let hud = model.hud { HUDView(hud: hud).transition(.notch) }
        case .open:
            OpenView(namespace: namespace).transition(.notch)
        }
    }
}

/// Closed, with nothing going on.
struct RestingView: View {
    @ObservedObject var settings = Services.shared.settings
    @ObservedObject var model = Services.shared.notch

    var body: some View {
        if settings.clockInNotch {
            ClockText(size: model.layout.closedHeight * 0.72)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The time as iPhone and Mac lock screens write it: San Francisco, no AM or PM.
struct ClockText: View {
    let size: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let time = Clock.time(timeline.date)
            Text(time)
                .font(.system(size: size.rounded(), weight: .semibold))
                .foregroundStyle(Ink.primary)
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(Motion.change, value: time)
                .accessibilityLabel(timeline.date.formatted(date: .omitted, time: .shortened))
        }
    }
}

/// While something plays, the time sits in its own drop beside the notch.
struct ClockDrop: View {
    static let gap: CGFloat = 8
    let height: CGFloat

    var body: some View {
        ClockText(size: height * 0.62)
            .padding(.horizontal, height * 0.4)
            .frame(height: height)
            .modifier(IslandSurface(Capsule()))
    }
}

/// Closed, with music or a timer running.
struct LiveView: View {
    let namespace: Namespace.ID
    @ObservedObject var music = Services.shared.music
    @ObservedObject var timer = Services.shared.timer
    @ObservedObject var settings = Services.shared.settings
    @ObservedObject var model = Services.shared.notch

    var body: some View {
        let height = model.layout.closedHeight
        HStack(spacing: 8) {
            if let track = music.track {
                Artwork(image: music.artwork, size: height - 6, radius: model.layout.radii(.live).bottom - 3)
                    .matchedGeometryEffect(id: "art", in: namespace)
                if settings.titleInNotch {
                    song(track).frame(maxWidth: .infinity, alignment: .leading)
                } else if timer.endDate != nil {
                    Spacer(minLength: 0)
                }
            } else {
                Image(systemName: "timer").font(.islandLabel).foregroundStyle(Ink.timer).padding(.leading, 4)
                Spacer(minLength: 0)
            }
            if let end = timer.endDate {
                Text(timerInterval: Date()...max(end, Date()), countsDown: true)
                    .font(.islandLabel.monospacedDigit())
                    .foregroundStyle(Ink.timer)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 48, alignment: .trailing)
            } else if let track = music.track {
                WaveView(isPlaying: track.isPlaying, tint: Color(nsColor: music.tint), isWide: true)
                    // Without the song's name the wave gets the whole notch.
                    .frame(width: settings.titleInNotch ? 60 : nil, height: height - 6)
                    .matchedGeometryEffect(id: "wave", in: namespace)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(height: height)
    }

    /// The artist joins in only when there is room for all of it.
    private func song(_ track: NowPlayingTrack) -> some View {
        let title = Text(track.title).font(.islandLabel).foregroundStyle(Ink.primary)
        return ViewThatFits(in: .horizontal) {
            if !track.artist.isEmpty {
                HStack(spacing: 6) {
                    title
                    Text(track.artist).font(.islandBody).foregroundStyle(Ink.secondary)
                }
            }
            title
        }
        .lineLimit(1)
        .id(track.identity)
        .transition(.opacity)
        .animation(Motion.change, value: track.identity)
    }
}

/// A short look at a song that has just started.
struct PeekView: View {
    let namespace: Namespace.ID
    @ObservedObject var music = Services.shared.music

    var body: some View {
        HStack(spacing: 12) {
            Artwork(image: music.artwork, size: 46, radius: 8).matchedGeometryEffect(id: "art", in: namespace)
            VStack(alignment: .leading, spacing: 2) {
                Text(music.track?.title ?? "").font(.islandTitle).foregroundStyle(Ink.primary)
                Text(music.track?.artist ?? "").font(.islandBody).foregroundStyle(Ink.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            WaveView(isPlaying: music.track?.isPlaying == true, tint: Color(nsColor: music.tint), isWide: true)
                .frame(width: 76, height: 28)
                .matchedGeometryEffect(id: "wave", in: namespace)
        }
        .padding(.leading, 12)
        .padding(.trailing, 20)
        .frame(maxHeight: .infinity)
    }
}

struct HUDView: View {
    let hud: HUD

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: hud.symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(hud.tint ?? Ink.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28)
            if let value = hud.value {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.track)
                        Capsule().fill(Ink.primary).frame(width: geometry.size.width * value)
                    }
                }
                .frame(height: 6)
                Text("\(Int((value * 100).rounded()))")
                    .font(.islandLabel.monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(Ink.primary)
                    .frame(width: 28, alignment: .trailing)
            } else {
                Text(hud.title).font(.islandLabel).foregroundStyle(Ink.primary).lineLimit(1)
                Spacer(minLength: 8)
                Text(hud.detail).font(.islandLabel.monospacedDigit())
                    .foregroundStyle(hud.tint ?? Ink.secondary)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(hud.title)
    }
}

struct OpenView: View {
    /// Every tab lines up on the same height and the same side columns.
    static let contentHeight: CGFloat = 136
    static let sideColumn: CGFloat = 164

    let namespace: Namespace.ID
    @ObservedObject var model = Services.shared.notch
    @ObservedObject var battery = Services.shared.battery
    @ObservedObject var weather = Services.shared.weather
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(NotchTab.allCases) { tab in
                    Button { model.open(tab) } label: {
                        Image(systemName: tab.symbol)
                            .font(.islandLabel)
                            .foregroundStyle(model.tab == tab ? Ink.primary : Ink.muted)
                            .frame(width: 40, height: 24)
                            .background {
                                if model.tab == tab {
                                    Capsule().fill(Ink.fill).matchedGeometryEffect(id: "tab", in: tabs)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(tab.rawValue.capitalized)
                    .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
                    .help(tab.rawValue.capitalized)
                }
                Spacer()
                ClockText(size: 15).padding(.trailing, 8)
                if let report = weather.report {
                    HStack(spacing: 4) {
                        Image(systemName: report.symbol)
                        Text("\(report.temperature)°")
                    }
                    .padding(.trailing, 8)
                }
                if let percent = battery.percent {
                    HStack(spacing: 4) {
                        Image(systemName: battery.symbol).foregroundStyle(battery.tint ?? Ink.secondary)
                        Text("\(percent)%")
                    }
                }
                IconButton(symbol: "gearshape.fill", label: "Settings", size: 12, isActive: false) {
                    model.close()
                    model.openSettings()
                }
                .padding(.trailing, -8)
            }
            .font(.islandLabel.monospacedDigit())
            .foregroundStyle(Ink.secondary)
            .padding(.top, 8)
            .frame(height: 38)

            Group {
                switch model.tab {
                case .home: HomeView(namespace: namespace)
                case .shelf: ShelfView()
                case .tools: ToolsView()
                }
            }
            .transition(.notch)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }
}
