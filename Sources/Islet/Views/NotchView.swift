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
                Artwork(image: music.artwork, size: height - 7)
                    .matchedGeometryEffect(id: "art", in: namespace)
                Group {
                    if settings.titleInNotch {
                        Text(track.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                Image(systemName: "timer").font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange)
                Spacer()
            }
            if let end = timer.endDate {
                Text(timerInterval: Date()...max(end, Date()), countsDown: true)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44, alignment: .trailing)
            } else if let track = music.track {
                WaveView(isPlaying: track.isPlaying, tint: Color(nsColor: music.tint))
                    .frame(width: 22, height: height - 10)
                    .matchedGeometryEffect(id: "wave", in: namespace)
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, 10)
        .frame(height: height)
    }
}

/// A short look at a song that has just started.
struct PeekView: View {
    let namespace: Namespace.ID
    @ObservedObject var music = Services.shared.music

    var body: some View {
        HStack(spacing: 12) {
            Artwork(image: music.artwork, size: 46).matchedGeometryEffect(id: "art", in: namespace)
            VStack(alignment: .leading, spacing: 2) {
                Text(music.track?.title ?? "").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(music.track?.artist ?? "").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            WaveView(isPlaying: music.track?.isPlaying == true, tint: Color(nsColor: music.tint))
                .frame(width: 30, height: 26)
                .matchedGeometryEffect(id: "wave", in: namespace)
        }
        .padding(.horizontal, 16)
        .frame(maxHeight: .infinity)
    }
}

struct HUDView: View {
    let hud: HUD

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: hud.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(hud.tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28)
            if let value = hud.value {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white).frame(width: geometry.size.width * value)
                    }
                }
                .frame(height: 6)
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 28, alignment: .trailing)
            } else {
                Text(hud.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 8)
                Text(hud.detail).font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(hud.tint == .white ? .white.opacity(0.6) : hud.tint)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(hud.title)
    }
}

struct OpenView: View {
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(model.tab == tab ? 1 : 0.45))
                            .frame(width: 38, height: 24)
                            .background {
                                if model.tab == tab {
                                    Capsule().fill(.white.opacity(0.16)).matchedGeometryEffect(id: "tab", in: tabs)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(tab.rawValue.capitalized)
                }
                Spacer()
                if let report = weather.report {
                    Label("\(report.temperature)°", systemImage: report.symbol)
                        .symbolRenderingMode(.multicolor)
                        .padding(.trailing, 8)
                }
                if let percent = battery.percent {
                    HStack(spacing: 5) {
                        Text("\(percent)%")
                        Image(systemName: battery.symbol).foregroundStyle(battery.color)
                    }
                }
                IconButton(symbol: "gearshape.fill", label: "Settings", size: 12, isActive: false) {
                    model.close()
                    model.openSettings()
                }
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.75))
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}
