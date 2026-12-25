// A stand-in music app: plays a quiet tone and reports a song to macOS.
import AppKit
import AVFoundation
import MediaPlayer

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let engine = AVAudioEngine()
var phase = 0.0
let node = AVAudioSourceNode { _, _, frames, list in
    for buffer in UnsafeMutableAudioBufferListPointer(list) {
        let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
        for i in 0..<Int(frames) { samples[i] = Float(sin(phase + Double(i) * 0.03)) * 0.1 }
    }
    phase += Double(frames) * 0.03
    return noErr
}
engine.attach(node)
engine.connect(node, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
do { try engine.start() } catch { print("no audio device: \(error)") }

let center = MPNowPlayingInfoCenter.default()
let remote = MPRemoteCommandCenter.shared()
func report(_ title: String, playing: Bool) {
    center.nowPlayingInfo = [
        MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: "Test Artist", MPMediaItemPropertyAlbumTitle: "Test Album",
        MPMediaItemPropertyPlaybackDuration: 200.0, MPNowPlayingInfoPropertyElapsedPlaybackTime: 40.0,
        MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
    ]
    center.playbackState = playing ? .playing : .paused
}
var playing = true
remote.playCommand.addTarget { _ in playing = true; report("First Song", playing: true); return .success }
remote.pauseCommand.addTarget { _ in playing = false; report("First Song", playing: false); return .success }
remote.togglePlayPauseCommand.addTarget { _ in playing.toggle(); print("toggled"); report("First Song", playing: playing); return .success }
remote.nextTrackCommand.addTarget { _ in print("next"); report("Second Song", playing: true); return .success }
report("First Song", playing: true)
setbuf(stdout, nil)
app.run()
