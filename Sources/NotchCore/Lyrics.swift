import Foundation

/// Time-synced lyrics in LRC format.
public struct Lyrics: Equatable {
    public struct Line: Equatable {
        public let time: Double
        public let text: String
        public init(time: Double, text: String) {
            self.time = time
            self.text = text
        }
    }

    public let lines: [Line]

    public init(lines: [Line]) { self.lines = lines.sorted { $0.time < $1.time } }

    public init?(lrc: String) {
        var parsed: [Line] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw).drop(while: \.isWhitespace)
            var times: [Double] = []
            // One line can carry several stamps: [00:10.00][01:10.00]Chorus
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                guard let time = Self.seconds(rest[rest.index(after: rest.startIndex)..<close]) else { break }
                times.append(time)
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            parsed += times.map { Line(time: $0, text: text) }
        }
        guard !parsed.isEmpty else { return nil }
        self.init(lines: parsed)
    }

    private static func seconds(_ stamp: Substring) -> Double? {
        let parts = stamp.split(separator: ":")
        guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    /// Index of the line being sung, or nil before the first one.
    public func index(at position: Double) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].time <= position { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    public func text(at position: Double) -> String? {
        guard let index = index(at: position), !lines[index].text.isEmpty else { return nil }
        return lines[index].text
    }
}
