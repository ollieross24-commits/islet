import SwiftUI
import NotchCore

struct HomeView: View {
    let namespace: Namespace.ID

    var body: some View {
        HStack(spacing: 20) {
            PlayerView(namespace: namespace)
            Rectangle().fill(Ink.hairline).frame(width: 1)
            CalendarView().frame(width: OpenView.sideColumn)
        }
        .frame(height: OpenView.contentHeight)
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
                    Artwork(image: music.artwork, size: OpenView.contentHeight, radius: 10)
                        .matchedGeometryEffect(id: "art", in: namespace)
                        .overlay(alignment: .bottomTrailing) {
                            if let icon = music.sourceIcon {
                                Image(nsImage: icon).resizable().frame(width: 28, height: 28).padding(4)
                            }
                        }
                        .scaleEffect(track.isPlaying ? 1 : 0.94)
                        .animation(Motion.change, value: track.isPlaying)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Open \(music.sourceName)")

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.islandTitle).foregroundStyle(Ink.primary)
                            Text(track.artist.isEmpty ? music.sourceName : track.artist)
                                .font(.islandBody).foregroundStyle(Ink.secondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        WaveView(isPlaying: track.isPlaying, tint: Color(nsColor: music.tint))
                            .frame(width: 26, height: 24)
                            .matchedGeometryEffect(id: "wave", in: namespace)
                    }
                    Spacer(minLength: 0)
                    if lyrics.lyrics != nil {
                        LyricLine()
                        Spacer(minLength: 0)
                    }
                    Scrubber(tint: Color(nsColor: music.tint))
                    Spacer(minLength: 0)
                    TransportControls()
                }
            }
        } else {
            VStack(spacing: 4) {
                WaveMark().frame(width: 28, height: 24).foregroundStyle(Ink.muted).padding(.bottom, 8)
                Text("Nothing playing").font(.islandTitle).foregroundStyle(Ink.primary)
                Text("Play something in any app and it shows up here")
                    .font(.islandBody).foregroundStyle(Ink.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct TransportControls: View {
    @ObservedObject var music = Services.shared.music

    var body: some View {
        let track = music.track
        HStack(spacing: 4) {
            IconButton(symbol: "shuffle", label: "Shuffle", size: 12, isActive: track?.shuffleMode != 1) { music.toggleShuffle() }
            Spacer(minLength: 0)
            IconButton(symbol: "backward.fill", label: "Previous", size: 16, target: 36) { music.send(.previous) }
            IconButton(symbol: track?.isPlaying == true ? "pause.fill" : "play.fill",
                       label: track?.isPlaying == true ? "Pause" : "Play", size: 22, target: 40) { music.send(.toggle) }
            IconButton(symbol: "forward.fill", label: "Next", size: 16, target: 36) { music.send(.next) }
            Spacer(minLength: 0)
            IconButton(symbol: track?.repeatMode == 2 ? "repeat.1" : "repeat", label: "Repeat", size: 12,
                       isActive: track?.repeatMode != 1) { music.cycleRepeat() }
        }
        .frame(height: 40)
        // Lines the outer glyphs, not their round hover areas, up with the times above.
        .padding(.horizontal, -6)
    }
}

struct CalendarView: View {
    @ObservedObject var calendar = Services.shared.calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.everyMinute) { timeline in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(timeline.date, format: .dateTime.day()).font(.islandFigure).foregroundStyle(Ink.primary)
                    Text(timeline.date, format: .dateTime.weekday(.wide)).font(.islandLabel).foregroundStyle(Ink.secondary)
                }
            }
            if !calendar.isAllowed {
                Button("Show my events") { calendar.connect() }.buttonStyle(PillStyle())
            } else if calendar.items.isEmpty {
                Text("No more events today or tomorrow").font(.islandBody).foregroundStyle(Ink.secondary)
            } else {
                ForEach(calendar.items.prefix(2)) { item in
                    HStack(spacing: 8) {
                        Capsule().fill(Color(cgColor: item.color)).frame(width: 3, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.islandLabel).foregroundStyle(Ink.primary)
                            Text(when(item)).font(.islandCaption.monospacedDigit()).foregroundStyle(Ink.secondary)
                        }
                        .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    func makeBody(configuration: Configuration) -> some View { Pill(configuration: configuration, isOn: isOn) }

    private struct Pill: View {
        let configuration: Configuration
        let isOn: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.islandLabel)
                .foregroundStyle(isOn ? Ink.surface : Ink.primary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(isOn ? Ink.primary.opacity(isHovered ? 0.86 : 1) : isHovered ? Ink.fillHover : Ink.fill))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(Motion.feedback, value: configuration.isPressed)
                .onHover { hovering in withAnimation(Motion.feedback) { isHovered = hovering } }
        }
    }
}
