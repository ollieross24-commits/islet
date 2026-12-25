import SwiftUI
import NotchCore

struct LockScreenView: View {
    @ObservedObject var model: LockScreenModel
    @ObservedObject var music = Services.shared.music
    @ObservedObject var lyrics = Services.shared.lyrics
    @ObservedObject var battery = Services.shared.battery
    @ObservedObject var weather = Services.shared.weather

    var body: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if let report = weather.report {
                    chip { Image(systemName: report.symbol).symbolRenderingMode(.multicolor); Text("\(report.temperature)°") }
                }
                if let percent = battery.percent {
                    chip { Image(systemName: battery.symbol).foregroundStyle(battery.color); Text("\(percent)%") }
                }
            }
            if let track = music.track { player(track) }
        }
        .padding(24)
        .frame(width: 420, height: 270)
        .scaleEffect(model.isVisible ? 1 : 0.9, anchor: .bottom)
        .blur(radius: model.isVisible ? 0 : 12)
        .opacity(model.isVisible ? 1 : 0)
        .environment(\.colorScheme, .dark)
    }

    private func player(_ track: NowPlayingTrack) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Artwork(image: music.artwork, size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    Text(track.artist.isEmpty ? music.sourceName : track.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                WaveView(isPlaying: track.isPlaying, tint: Color(nsColor: music.tint), spacing: 2.6).frame(width: 34, height: 30)
            }
            if lyrics.lyrics != nil { LyricLine(size: 13) }
            Scrubber(tint: .white)
            TransportControls(scale: 1.05)
        }
        .padding(16)
        .background {
            ZStack {
                Color.black.opacity(0.62)
                // A soft wash of the album art, since the lock screen can't be blurred from here.
                if let artwork = music.artwork {
                    Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill).blur(radius: 50).opacity(0.4)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
    }

    private func chip<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6, content: content)
            .font(.system(size: 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Capsule().fill(.black.opacity(0.5)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
    }
}
