import XCTest
@testable import NotchCore

final class NowPlayingTests: XCTestCase {
    private func line(_ json: String) -> Data { Data((json + "\n").utf8) }

    func testDiffsMergeAndNullsRemove() throws {
        var stream = NowPlayingStream()
        let first = stream.feed(line(#"{"type":"data","diff":false,"payload":{"title":"A","artist":"B","playing":true,"durationMicros":200000000,"elapsedTimeMicros":10000000,"timestampEpochMicros":1000000000,"artworkData":"xyz","parentApplicationBundleIdentifier":"com.apple.Safari","bundleIdentifier":"com.apple.WebKit.GPU"}}"#))
        let track = try XCTUnwrap(try XCTUnwrap(first))
        XCTAssertEqual(track.bundleID, "com.apple.Safari")
        XCTAssertEqual(track.duration, 200)
        XCTAssertEqual(track.position(at: Date(timeIntervalSince1970: 1005)), 15, accuracy: 0.001)

        let second = stream.feed(line(#"{"type":"data","diff":true,"payload":{"playing":false,"artworkData":null}}"#))
        let paused = try XCTUnwrap(try XCTUnwrap(second))
        XCTAssertEqual(paused.title, "A")
        XCTAssertFalse(paused.isPlaying)
        XCTAssertNil(paused.artworkBase64)
        XCTAssertEqual(paused.position(at: Date(timeIntervalSince1970: 9999)), 10)
    }

    func testChunksSplitMidLineAndEmptyPayload() throws {
        var stream = NowPlayingStream()
        let data = line(#"{"type":"data","diff":false,"payload":{"title":"Song é","playing":true}}"#)
        XCTAssertTrue(stream.feed(data.prefix(40)) == nil)
        XCTAssertEqual(try XCTUnwrap(try XCTUnwrap(stream.feed(data.dropFirst(40)))).title, "Song é")
        let cleared = stream.feed(line(#"{"type":"data","diff":false,"payload":{}}"#))
        guard case .some(.none) = cleared else { return XCTFail("expected an explicit nothing-playing update") }
    }

    func testGarbageIsIgnored() {
        var stream = NowPlayingStream()
        XCTAssertTrue(stream.feed(line("not json")) == nil)
    }

    func testPositionClampsToDuration() {
        let track = NowPlayingTrack(title: "T", isPlaying: true, duration: 30, elapsed: 29, timestamp: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(track.position(at: Date(timeIntervalSince1970: 100)), 30)
    }
}

final class LyricsTests: XCTestCase {
    func testParsesStampsMetadataAndRepeats() throws {
        let lyrics = try XCTUnwrap(Lyrics(lrc: "[ar:Someone]\n[00:10.50]Hello\n[00:05.00][01:00.00]Chorus\n[00:20.00]"))
        XCTAssertEqual(lyrics.lines.map(\.time), [5, 10.5, 20, 60])
        XCTAssertNil(lyrics.text(at: 1))
        XCTAssertEqual(lyrics.text(at: 5), "Chorus")
        XCTAssertEqual(lyrics.text(at: 19.9), "Hello")
        XCTAssertNil(lyrics.text(at: 25))
        XCTAssertEqual(lyrics.text(at: 500), "Chorus")
    }

    func testPlainTextIsRejected() { XCTAssertNil(Lyrics(lrc: "just words")) }
}

final class SpectrumTests: XCTestCase {
    private func run(frequency: Double, seconds: Double = 0.5, amplitude: Float = 0.5) -> [Float] {
        let analyzer = SpectrumAnalyzer()
        for i in 0..<Int(48_000 * seconds) {
            analyzer.add(amplitude * Float(sin(2 * Double.pi * frequency * Double(i) / 48_000)), sampleRate: 48_000)
        }
        return analyzer.levels
    }

    func testBassAndTrebleLightDifferentBars() {
        let bass = run(frequency: 100), treble = run(frequency: 8_000)
        XCTAssertEqual(bass.firstIndex(of: bass.max()!), 0)
        XCTAssertEqual(treble.firstIndex(of: treble.max()!), 5)
        XCTAssertGreaterThan(bass[0], 0.9)
        XCTAssertLessThan(bass[5], 0.3)
    }

    func testSilenceIsFlatAndQuietMusicStillMoves() {
        XCTAssertEqual(run(frequency: 440, amplitude: 0).max()!, 0)
        XCTAssertGreaterThan(run(frequency: 440, seconds: 12, amplitude: 0.01).max()!, 0.5)
    }

    func testWideWaveKeepsBassInTheMiddleAndStaysInRange() {
        let bass: [Float] = [1, 0.4, 0.1, 0, 0, 0]
        for step in 0..<300 {
            let bars = (0..<17).map { WideWave.level(bar: $0, of: 17, bands: bass, time: Double(step) * 0.05) }
            XCTAssertTrue(bars.allSatisfy { (0...1).contains($0) })
            XCTAssertGreaterThan(bars[8], bars[0])
            XCTAssertGreaterThan(bars[8], bars[16])
        }
        XCTAssertEqual(WideWave.level(bar: 3, of: 17, bands: Array(repeating: 0, count: 6), time: 1), 0)
    }

    func testSimulatedWaveStaysInRange() {
        for step in 0..<2_000 {
            let level = SimulatedWave.level(bar: step % 6, time: Double(step) * 0.03)
            XCTAssertTrue((0.12...1).contains(level))
        }
    }
}

final class LayoutTests: XCTestCase {
    func testEveryStateFitsTheCanvas() {
        for height in [24.0, 32, 50] {
            for width in [120.0, 190, 300] {
                let layout = NotchLayout(closedHeight: height, idleWidth: width)
                for state in [NotchPresentation.idle, .live, .peek, .hud, .open] {
                    let size = layout.size(state), top = layout.radii(state).top
                    XCTAssertLessThanOrEqual(size.width + top * 2, NotchLayout.canvas.width)
                    XCTAssertLessThanOrEqual(size.height, NotchLayout.canvas.height)
                }
            }
        }
    }

    func testMenuBarHeight() {
        XCTAssertEqual(NotchLayout.closedHeight(screenTop: 900, visibleTop: 876), 24)
        XCTAssertEqual(NotchLayout.closedHeight(screenTop: 900, visibleTop: 900), 24)
    }

    func testClock() {
        XCTAssertEqual(Clock.string(187), "3:07")
        XCTAssertEqual(Clock.string(3729), "1:02:09")
        XCTAssertEqual(Clock.string(.nan), "0:00")
    }

    func testTimeOfDay() throws {
        let evening = Date(timeIntervalSince1970: 21 * 3600 + 5 * 60), utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        for (locale, time) in [("en_CA", "9:05"), ("en_US", "9:05"), ("de_DE", "21:05"), ("ko_KR", "9:05")] {
            XCTAssertEqual(Clock.time(evening, locale: Locale(identifier: locale), timeZone: utc), time, locale)
        }
    }
}

final class ReleaseTests: XCTestCase {
    private func json(name: String, asset: String = "Islet.zip") -> Data {
        Data(#"{"name":"\#(name)","assets":[{"name":"snapshots.zip","url":"https://api.github.com/a/1"},{"name":"\#(asset)","url":"https://api.github.com/a/2","digest":"sha256:ABCD"}]}"#.utf8)
    }

    func testReadsBuildAndZip() throws {
        let release = try XCTUnwrap(Release(json: json(name: "Islet preview build 42")))
        XCTAssertEqual(release.build, 42)
        XCTAssertEqual(release.zip.absoluteString, "https://api.github.com/a/2")
        XCTAssertEqual(release.sha256, "abcd")
    }

    func testIgnoresReleasesItCannotCompareOrDownload() {
        XCTAssertNil(Release(json: json(name: "Islet preview")))
        XCTAssertNil(Release(json: json(name: "Islet preview build x")))
        XCTAssertNil(Release(json: json(name: "Islet preview build 42", asset: "Other.zip")))
        XCTAssertNil(Release(json: Data("not json".utf8)))
    }
}
