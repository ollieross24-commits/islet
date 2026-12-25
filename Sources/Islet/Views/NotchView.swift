import SwiftUI
import UniformTypeIdentifiers
import NotchCore

struct NotchView: View {
    @ObservedObject var model = Services.shared.notch
    @ObservedObject var music = Services.shared.music
    @Namespace private var namespace

    var body: some View {
        let state = model.presentation
        let size = model.layout.size(state), radii = model.layout.radii(state)
        let shape = NotchShape(top: radii.top, bottom: radii.bottom)

        ZStack(alignment: .top) {
            shape.fill(.black)
                .shadow(color: .black.opacity(state == .open ? 0.45 : 0), radius: 16, y: 6)
            content(state)
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .overlay {
            if model.isDropTarget {
                shape.stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [6, 5])).padding(4)
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $model.isDropTarget) { providers in
            Services.shared.shelf.add(providers)
            return true
        }
        .offset(y: model.isHidden ? -size.height - 12 : 0)
        .frame(width: NotchLayout.canvas.width, height: NotchLayout.canvas.height, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func content(_ state: NotchPresentation) -> some View {
        switch state {
        case .idle:
            Color.clear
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
                Artwork(image: music.artwork, size: height - 8, radius: 5)
                    .matchedGeometryEffect(id: "art", in: namespace)
                Group {
                    if settings.titleInNotch {
                        Text(track.title).font(.islandCaption.weight(.medium)).foregroundStyle(Ink.primary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                Image(systemName: "timer").font(.islandLabel).foregroundStyle(.orange)
                Spacer()
            }
            if let end = timer.endDate {
                Text(timerInterval: Date()...max(end, Date()), countsDown: true)
                    .font(.islandCaption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44, alignment: .trailing)
            } else if let track = music.track {
                WaveView(isPlaying: track.isPlaying, tint: Color(nsColor: music.tint))
                    .frame(width: 22, height: height - 10)
                    .matchedGeometryEffect(id: "wave", in: namespace)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .frame(height: height)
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
            WaveView(isPlaying: music.track?.isPlaying == true, tint: Color(nsColor: music.tint))
                .frame(width: 26, height: 24)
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
                .foregroundStyle(hud.tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28)
            if let value = hud.value {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.track)
                        Capsule().fill(.white).frame(width: geometry.size.width * value)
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
                    .foregroundStyle(hud.tint == .white ? Ink.secondary : hud.tint)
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
                if let report = weather.report {
                    HStack(spacing: 4) {
                        Image(systemName: report.symbol)
                        Text("\(report.temperature)°")
                    }
                    .padding(.trailing, 8)
                }
                if let percent = battery.percent {
                    HStack(spacing: 4) {
                        Image(systemName: battery.symbol).foregroundStyle(battery.color == .white ? Ink.secondary : battery.color)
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
