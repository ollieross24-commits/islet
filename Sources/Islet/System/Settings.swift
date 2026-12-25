import SwiftUI

final class Settings: ObservableObject {
    @AppStorage("look") var look = Look.automatic
    @AppStorage("mode") var mode = Mode.system
    @AppStorage("welcomed") var welcomed = false
    @AppStorage("idleWidth") var idleWidth = 190.0
    @AppStorage("openOnHover") var openOnHover = true
    @AppStorage("haptics") var haptics = true
    @AppStorage("hideInFullScreen") var hideInFullScreen = true
    @AppStorage("liveWaves") var liveWaves = true
    @AppStorage("songPeek") var songPeek = true
    @AppStorage("clockInNotch") var clockInNotch = true
    @AppStorage("titleInNotch") var titleInNotch = true
    @AppStorage("lyrics") var lyrics = true
    @AppStorage("volumeHUD") var volumeHUD = true
    @AppStorage("replaceSystemHUD") var replaceSystemHUD = false
    @AppStorage("weather") var weather = false
    @AppStorage("clipboardHistory") var clipboardHistory = false
    @AppStorage("autoUpdate") var autoUpdate = false
    @AppStorage("lockScreen") var lockScreen = true
}
