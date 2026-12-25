import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings = Services.shared.settings
    @ObservedObject var audio = Services.shared.audio
    @ObservedObject var system = Services.shared.system
    @ObservedObject var calendar = Services.shared.calendar
    @ObservedObject var weather = Services.shared.weather
    @ObservedObject var updates = Services.shared.updates
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Notch") {
                Toggle("Open Islet when I log in", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            opensAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Slider(value: $settings.idleWidth, in: 120...300) { Text("Width") }
                Toggle("Show the time when nothing is playing", isOn: $settings.clockInNotch)
                Toggle("Open when the pointer is over it", isOn: $settings.openOnHover)
                Toggle("Hide while an app is full screen", isOn: $settings.hideInFullScreen)
                Toggle("Haptic feedback on the trackpad", isOn: $settings.haptics)
            }
            Section("Updates") {
                Toggle(isOn: $settings.autoUpdate) {
                    Text("Install updates automatically")
                    Text("Restarts Islet for a moment when the notch is not in use, which clears the clipboard history. When off, you choose when.")
                }
                .onChange(of: settings.autoUpdate) { _, on in if on { updates.installIfQuiet() } }
                LabeledContent {
                    if case .ready = updates.status {
                        Button("Update now") { updates.install() }
                    } else {
                        Button("Check now") { updates.check() }
                            .disabled(updates.build == 0 || updates.status == .checking || updates.status == .downloading)
                    }
                } label: {
                    Text(updates.build == 0 ? "Built on this Mac" : "Build \(updates.build)")
                    Text(updateStatus)
                }
            }
            Section("Appearance") {
                if Look.hasGlass {
                    Picker(selection: $settings.look) {
                        Text("Automatic").tag(Look.automatic)
                        Text("Liquid Glass").tag(Look.glass)
                        Text("Solid").tag(Look.solid)
                    } label: {
                        Text("Style")
                        Text(styleNote)
                    }
                } else {
                    LabeledContent {
                        Text("Solid")
                    } label: {
                        Text("Style")
                        Text("Liquid Glass needs macOS 26 or later.")
                    }
                }
                Picker("Mode", selection: $settings.mode) {
                    Text("Match system").tag(Mode.system)
                    Text("Light").tag(Mode.light)
                    Text("Dark").tag(Mode.dark)
                }
            }
            Section("Music") {
                Toggle(isOn: $settings.liveWaves) {
                    Text("Sound waves follow the music")
                    Text(waveStatus)
                }
                if settings.liveWaves, audio.status == .waiting || audio.status == .failed {
                    Button("Open sound permissions") { openPrivacy("Privacy_AudioCapture") }
                }
                Toggle("Show the song and artist in the closed notch", isOn: $settings.titleInNotch)
                Toggle("Show each new song for a moment", isOn: $settings.songPeek)
                Toggle(isOn: $settings.lyrics) {
                    Text("Lyrics")
                    Text("Looks up the song's title, artist, album and length on lrclib.net.")
                }
            }
            Section("Lock screen") {
                Toggle("Show the player on the lock screen", isOn: $settings.lockScreen)
                Button("Preview it here") { Services.shared.notch.previewLockScreen() }
            }
            Section("Volume and brightness") {
                Toggle("Show volume changes in the notch", isOn: $settings.volumeHUD)
                Toggle(isOn: $settings.replaceSystemHUD) {
                    Text("Replace the macOS pop-ups")
                    Text("Needs Accessibility permission to catch the volume and brightness keys.")
                }
                if system.needsAccessibility {
                    Button("Open Accessibility permissions") { openPrivacy("Privacy_Accessibility") }
                }
            }
            Section("Widgets") {
                LabeledContent("Calendar") {
                    if calendar.isAllowed { Text("Connected") } else { Button("Connect") { calendar.connect() } }
                }
                Toggle(isOn: Binding(get: { settings.weather }, set: { on in
                    if on { weather.connect() } else {
                        settings.weather = false
                        weather.disconnect()
                    }
                })) {
                    Text("Weather")
                    Text(weather.isDenied ? "Location is off for Islet in System Settings." : "Sends your rough location to open-meteo.com.")
                }
                Toggle(isOn: $settings.clipboardHistory) {
                    Text("Clipboard history")
                    Text("Kept in memory only and gone when Islet quits.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
    }

    private var updateStatus: String {
        switch updates.status {
        case .off: return updates.build == 0 ? "Copies built on this Mac don't update themselves." : "Not checked yet."
        case .checking: return "Checking…"
        case .current: return "Up to date."
        case .downloading: return "Downloading a new version…"
        case .ready(let build): return settings.autoUpdate ? "Build \(build) is ready and installs when the notch is not in use." : "Build \(build) is ready."
        case .notInApplications: return "Move Islet to the Applications folder and open it again to get updates."
        case .failed(let reason): return reason
        }
    }

    private var styleNote: String {
        switch settings.look {
        case .automatic: return "Liquid Glass, or solid while Reduce Transparency is on in System Settings."
        case .glass: return "How clear it looks follows Appearance in System Settings."
        case .solid: return "Plain black or white."
        }
    }

    private var waveStatus: String {
        guard settings.liveWaves else { return "The waves play a made-up pattern instead." }
        switch audio.status {
        case .off: return "Starts when music plays. macOS will ask for permission once."
        case .waiting: return "No sound heard yet. If music is playing, allow Islet under System Audio Recording."
        case .listening: return "Following your Mac's sound."
        case .failed: return "Could not read your Mac's sound, so the waves are made up for now."
        }
    }

    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }
}
