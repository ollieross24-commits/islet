import Foundation

/// A snapshot of whatever the Mac reports as "now playing".
public struct NowPlayingTrack: Equatable {
    public var title: String
    public var artist: String
    public var album: String
    public var bundleID: String
    public var isPlaying: Bool
    public var rate: Double
    /// Seconds. Zero when the source does not report one (live streams).
    public var duration: Double
    /// Seconds into the track at `timestamp`.
    public var elapsed: Double
    public var timestamp: Date
    public var shuffleMode: Int
    public var repeatMode: Int
    public var artworkBase64: String?

    public init(title: String, artist: String = "", album: String = "", bundleID: String = "",
                isPlaying: Bool = false, rate: Double = 1, duration: Double = 0, elapsed: Double = 0,
                timestamp: Date = Date(), shuffleMode: Int = 1, repeatMode: Int = 1,
                artworkBase64: String? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.bundleID = bundleID
        self.isPlaying = isPlaying
        self.rate = rate
        self.duration = duration
        self.elapsed = elapsed
        self.timestamp = timestamp
        self.shuffleMode = shuffleMode
        self.repeatMode = repeatMode
        self.artworkBase64 = artworkBase64
    }

    /// Identifies the song, ignoring playback state.
    public var identity: String { "\(title)\u{1F}\(artist)\u{1F}\(album)" }

    public func position(at date: Date) -> Double {
        var value = elapsed
        if isPlaying { value += max(0, date.timeIntervalSince(timestamp)) * (rate > 0 ? rate : 1) }
        return duration > 0 ? min(max(0, value), duration) : max(0, value)
    }

    public func progress(at date: Date) -> Double {
        duration > 0 ? position(at: date) / duration : 0
    }
}

/// Rebuilds the full now playing state from the adapter's stream of partial JSON updates.
public struct NowPlayingStream {
    private var fields: [String: Any] = [:]
    private var pending = Data()

    public init() {}

    /// Feeds raw bytes and returns the state after the last complete line.
    /// The outer optional is nil when no complete update arrived; `.some(nil)` means nothing is playing.
    public mutating func feed(_ data: Data) -> NowPlayingTrack?? {
        pending.append(data)
        var result: NowPlayingTrack??
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = Data(pending[pending.startIndex..<newline])
            pending = Data(pending[pending.index(after: newline)...])
            if apply(line: line) { result = .some(track) }
        }
        return result
    }

    public mutating func reset() {
        fields = [:]
        pending = Data()
    }

    @discardableResult
    mutating func apply(line: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "data",
              let payload = object["payload"] as? [String: Any] else { return false }
        if object["diff"] as? Bool == true {
            for (key, value) in payload {
                if value is NSNull { fields.removeValue(forKey: key) } else { fields[key] = value }
            }
        } else {
            fields = payload.filter { !($0.value is NSNull) }
        }
        return true
    }

    var track: NowPlayingTrack? {
        guard let title = fields["title"] as? String, !title.isEmpty else { return nil }
        func number(_ key: String) -> Double? { (fields[key] as? NSNumber)?.doubleValue }
        let parent = fields["parentApplicationBundleIdentifier"] as? String
        return NowPlayingTrack(
            title: title,
            artist: fields["artist"] as? String ?? "",
            album: fields["album"] as? String ?? "",
            bundleID: parent ?? fields["bundleIdentifier"] as? String ?? "",
            isPlaying: fields["playing"] as? Bool ?? false,
            rate: number("playbackRate") ?? 1,
            duration: (number("durationMicros") ?? 0) / 1_000_000,
            elapsed: (number("elapsedTimeMicros") ?? 0) / 1_000_000,
            timestamp: number("timestampEpochMicros").map { Date(timeIntervalSince1970: $0 / 1_000_000) } ?? Date(),
            shuffleMode: Int(number("shuffleMode") ?? 1),
            repeatMode: Int(number("repeatMode") ?? 1),
            artworkBase64: fields["artworkData"] as? String
        )
    }
}
