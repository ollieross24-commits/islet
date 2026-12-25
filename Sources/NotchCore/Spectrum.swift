import Foundation

/// Turns raw audio samples into a handful of smoothed bar heights between 0 and 1.
public final class SpectrumAnalyzer {
    public let bandCount: Int
    public private(set) var levels: [Float]

    private let size = 1024
    private var samples: [Float]
    private var writeIndex = 0
    private let window: [Float]
    private let cosTable: [Float]
    private let sinTable: [Float]
    /// Follows the loudness of the song so quiet and loud tracks both fill the bars.
    private var ceiling: Float = 0.05

    public init(bandCount: Int = 6) {
        self.bandCount = bandCount
        levels = Array(repeating: 0, count: bandCount)
        samples = Array(repeating: 0, count: size)
        let n = size
        window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n - 1))) }
        cosTable = (0..<n / 2).map { Float(cos(2 * Double.pi * Double($0) / Double(n))) }
        sinTable = (0..<n / 2).map { Float(-sin(2 * Double.pi * Double($0) / Double(n))) }
    }

    /// Adds one mono sample. Returns true each time a new set of levels is ready.
    @discardableResult
    public func add(_ sample: Float, sampleRate: Double) -> Bool {
        samples[writeIndex] = sample
        writeIndex += 1
        guard writeIndex == size else { return false }
        writeIndex = 0
        analyze(sampleRate: sampleRate)
        return true
    }

    public func reset() {
        writeIndex = 0
        ceiling = 0.05
        levels = Array(repeating: 0, count: bandCount)
    }

    private func analyze(sampleRate: Double) {
        let magnitudes = transform()
        let lowest = 60.0, highest = min(12_000, sampleRate / 2)
        let binWidth = sampleRate / Double(size)
        var bands = [Float](repeating: 0, count: bandCount)
        for band in 0..<bandCount {
            let from = lowest * pow(highest / lowest, Double(band) / Double(bandCount))
            let to = lowest * pow(highest / lowest, Double(band + 1) / Double(bandCount))
            let first = min(max(1, Int((from / binWidth).rounded(.up))), size / 2 - 1)
            let last = min(max(first, Int((to / binWidth).rounded(.up)) - 1), size / 2 - 1)
            var peak: Float = 0
            for bin in first...last { peak = max(peak, magnitudes[bin]) }
            // Music carries far less energy up high, so lift those bands.
            bands[band] = peak * (1 + Float(band) * 0.9)
        }
        let loudest = bands.max() ?? 0
        ceiling = max(0.004, loudest > ceiling ? loudest : ceiling * 0.995)
        for band in 0..<bandCount {
            let target = min(1, (bands[band] / ceiling).squareRoot())
            let speed: Float = target > levels[band] ? 0.65 : 0.22
            levels[band] += (target - levels[band]) * speed
        }
    }

    /// In-place radix-2 FFT. 1024 points about 47 times a second is negligible work.
    private func transform() -> [Float] {
        var real = [Float](repeating: 0, count: size)
        var imaginary = [Float](repeating: 0, count: size)
        for i in 0..<size { real[i] = samples[i] * window[i] }
        var j = 0
        for i in 1..<size {
            var bit = size >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j |= bit
            if i < j { real.swapAt(i, j) }
        }
        var length = 2
        while length <= size {
            let half = length / 2, step = size / length
            var start = 0
            while start < size {
                for k in 0..<half {
                    let c = cosTable[k * step], s = sinTable[k * step]
                    let a = start + k, b = a + half
                    let re = real[b] * c - imaginary[b] * s
                    let im = real[b] * s + imaginary[b] * c
                    real[b] = real[a] - re
                    imaginary[b] = imaginary[a] - im
                    real[a] += re
                    imaginary[a] += im
                }
                start += length
            }
            length <<= 1
        }
        let scale = 4 / Float(size)
        return (0..<size / 2).map { (real[$0] * real[$0] + imaginary[$0] * imaginary[$0]).squareRoot() * scale }
    }
}

/// Spreads the few frequency bands over a wide row of bars.
public enum WideWave {
    /// Bass in the middle, treble towards both ends, tapering off at the edges.
    public static func level(bar: Int, of count: Int, bands: [Float], time: Double) -> Float {
        guard count > 1, let last = bands.indices.last else { return bands.first ?? 0 }
        let middle = Double(count - 1) / 2
        let distance = abs(Double(bar) - middle) / middle
        let position = distance * Double(last)
        let lower = min(last, Int(position)), upper = min(last, lower + 1)
        let mixed = bands[lower] + (bands[upper] - bands[lower]) * Float(position - Double(lower))
        // Neighbours share a band, so each bar gets its own ripple or they would move as one block.
        let ripple = 0.78 + 0.22 * sin(time * 9 + Double(bar) * 2.4)
        // Lifted, because these bars are small and have to read at a glance.
        return min(1, max(0, mixed * Float(1.4 * ripple * (1 - 0.35 * distance * distance))))
    }
}

/// A made-up but musical-looking wave for when the Mac's audio can't be read.
public enum SimulatedWave {
    public static func level(bar: Int, time: Double) -> Float {
        let phase = Double(bar) * 1.7
        let slow = sin(time * 3.1 + phase), fast = sin(time * 7.3 + phase * 2.3), beat = sin(time * 11.9 + phase * 0.6)
        return Float(min(1, max(0.12, 0.5 + 0.24 * slow + 0.18 * fast + 0.12 * beat)))
    }
}
