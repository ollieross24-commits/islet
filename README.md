# Islet

A fake notch for Macs that don't have one. It sits at the top centre of the screen, shows whatever is playing, and opens into widgets when you point at it. Needs macOS 14.2 or later.

- **Music**: any app the Mac reports as playing (Apple Music, Spotify, browsers and so on), with artwork, scrubbing, controls, synced lyrics and sound waves driven by the real audio.
- **Lock screen**: the same player, with battery and weather.
- **Notch pop-ups**: volume, brightness, charging, low battery, headphones, new songs.
- **Widgets**: calendar, weather, file shelf with AirDrop, timer, keep awake, clipboard history, CPU and memory, camera mirror.
- **Looks**: Liquid Glass or solid, light or dark. By default it follows the Mac: glass on macOS 26 and later unless Reduce Transparency is on, solid otherwise.

## Install

Every push to `main` builds the app: download `Islet.zip` from the `preview` release. Or build it on the Mac with `scripts/install.sh`.

The app is signed only for local use, so the first time macOS blocks it: System Settings, Privacy & Security, Open Anyway.

## Code

- `Sources/NotchCore`: logic with no Apple UI, tested with `swift test` on any platform.
- `Sources/Islet/System`: windows, mouse tracking, lock screen, settings.
- `Sources/Islet/Services`: music, audio, battery, calendar and so on.
- `Sources/Islet/Views`: SwiftUI.
- `Islet --snapshot <folder>` draws every state to PNG files.

Now playing, the lock screen and brightness rely on private macOS features, so an update from Apple can break them, and the app can't go on the Mac App Store as it is.
