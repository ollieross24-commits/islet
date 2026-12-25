import SwiftUI
import NotchCore

struct HomeView: View {
    let namespace: Namespace.ID

    var body: some View {
        HStack(spacing: 20) {
            PlayerView(namespace: namespace)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1).padding(.vertical, 10)
            CalendarView().frame(width: 172)
        }
    }
}

struct PlayerView: View {
    let namespace: Namespace.ID
    @ObservedObject var music = Services.shared.music
    @ObservedObject var lyrics = Services.shared.lyrics

    var body: some View {
        if let track = music.track {
            HStack(spacing: 16) {
                Button { music.openSource() } label: {
                    Artwork(image: music.artwork, size: 116)
                        .matchedGeometryEffect(id: "art", in: namespace)
                        .overlay(alignment: .bottomTrailing) {
                            if let icon = music.sourceIcon {
                                Image(nsImage: icon).resizable().frame(width: 28, height: 28).offset(x: 7, y: 7)
                            }
                        }
                        .scaleEffect(track.isPlaying ? 1 : 0.92)
                        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: track.isPlaying)
                        .shadow(color: Color(nsColor: music.tint).opacity(track.isPlaying && music.artwork != nil ? 0.28 : 0), radius: 18)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Open \(music.sourceName)")

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            Text(track.artist.isEmpty ? music.sourceName : track.artist)
                                .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6))
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        WaveView(isPlaying: track.isPlaying, tint: Color(nsColor: music.tint))
                            .frame(width: 26, height: 22)
                            .matchedGeometryEffect(id: "wave", in: namespace)
                    }
                    if lyrics.lyrics != nil {
                        Spacer(minLength: 2)
                        LyricLine()
                    }
                    Spacer(minLength: 2)
                    Scrubber(tint: Color(nsColor: music.tint))
                    Spacer(minLength: 2)
                    TransportControls()
                }
                .frame(height: 124)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note").font(.system(size: 26, weight: .medium)).foregroundStyle(.white.opacity(0.35))
                Text("Nothing playing").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Text("Play something in any app and it shows up here.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct TransportControls: View {
    @ObservedObject var music = Services.shared.music
    var scale: CGFloat = 1

    var body: some View {
        let track = music.track
        HStack(spacing: 6 * scale) {
            IconButton(symbol: "shuffle", label: "Shuffle", size: 12 * scale, isActive: track?.shuffleMode != 1) { music.toggleShuffle() }
            Spacer(minLength: 0)
            IconButton(symbol: "backward.fill", label: "Previous", size: 16 * scale) { music.send(.previous) }
            IconButton(symbol: track?.isPlaying == true ? "pause.fill" : "play.fill",
                       label: track?.isPlaying == true ? "Pause" : "Play", size: 21 * scale) { music.send(.toggle) }
                .frame(width: 44 * scale)
            IconButton(symbol: "forward.fill", label: "Next", size: 16 * scale) { music.send(.next) }
            Spacer(minLength: 0)
            IconButton(symbol: track?.repeatMode == 2 ? "repeat.1" : "repeat", label: "Repeat", size: 12 * scale,
                       isActive: track?.repeatMode != 1) { music.cycleRepeat() }
        }
        .frame(height: 38 * scale)
    }
}

struct CalendarView: View {
    @ObservedObject var calendar = Services.shared.calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TimelineView(.everyMinute) { timeline in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(timeline.date, format: .dateTime.day()).font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                    Text(timeline.date, format: .dateTime.weekday(.wide)).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                }
            }
            if !calendar.isAllowed {
                Button("Show my events") { calendar.connect() }.buttonStyle(PillStyle())
            } else if calendar.items.isEmpty {
                Text("No more events today or tomorrow").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            } else {
                ForEach(calendar.items.prefix(2)) { item in
                    HStack(spacing: 8) {
                        Capsule().fill(Color(cgColor: item.color)).frame(width: 3, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            Text(when(item)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                        }
                        .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
    }

    private func when(_ item: CalendarItem) -> String {
        let day = Calendar.current.isDateInTomorrow(item.start) ? "Tomorrow, " : ""
        if item.isAllDay { return day + "all day" }
        if item.start <= Date() { return "Until " + item.end.formatted(date: .omitted, time: .shortened) }
        return day + item.start.formatted(date: .omitted, time: .shortened)
    }
}

struct PillStyle: ButtonStyle {
    var isOn = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isOn ? .black : .white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.14))))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
