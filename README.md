# Islet

A fake notch for Macs that don't have one. It sits at the top centre of the screen, shows whatever is playing, and opens into widgets when you point at it. Needs macOS 14.2 or later. Its meant to be a free option of the paid notch apps but even better.

- **Music**: any app the Mac reports as playing (Apple Music, Spotify, browsers and so on), with artwork, scrubbing, controls, synced lyrics and sound waves driven by the real audio.
- **Lock screen**: the same player, with battery and weather.
- **Clock**: the time in the closed notch, or beside it while something plays.
- **Notch pop-ups**: volume, brightness, charging, low battery, headphones, new songs.
- **Widgets**: calendar, weather, file shelf with AirDrop, timer, keep awake, clipboard history, CPU and memory, camera mirror.
- **Looks**: Liquid Glass or solid, light or dark. By default it follows the Mac: glass on macOS 26 and later unless Reduce Transparency is on, solid otherwise.

## Install

Every push to `main` builds the app: download `Islet.zip` from the `preview` release. Or build it on the Mac with `scripts/install.sh`.

The app is signed only for local use, so the first time macOS blocks it: System Settings, Privacy & Security, Open Anyway.

## Updates

A copy in the Applications folder checks the `preview` release at launch, after waking and every 10 minutes. A newer build is downloaded and waits for a click on Update Islet now in the menu bar, or on Update now in Settings. With Install updates automatically on, it installs by itself while the notch is closed and no timer or keep awake is running. If the new build doesn't start within 30 seconds, the old one comes back and that build is skipped.

- The build number is the workflow's run number. The release title must end in `build <number>`, because that is what the app compares. Local builds are number 0 and never update.
- Checks are anonymous, so the repository has to be public.
- Each copy is signed again on the Mac with a certificate made there, so macOS keeps its permissions from one version to the next.
- To follow a branch: `defaults write app.islet.notch updateTag preview-<branch>`.

## Code

- `Sources/NotchCore`: logic with no Apple UI, tested with `swift test` on any platform.
- `Sources/Islet/System`: windows, mouse tracking, lock screen, settings.
- `Sources/Islet/Services`: music, audio, battery, calendar and so on.
- `Sources/Islet/Views`: SwiftUI.
- `Islet --snapshot <folder>` draws every state to PNG files.

Now playing, the lock screen, brightness and the full strength of the glass rely on private macOS features, so an update from Apple can break them, and the app can't go on the Mac App Store as it is.
