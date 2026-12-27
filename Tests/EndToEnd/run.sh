#!/bin/bash
# Drives the built app with a stand-in music player and takes a picture at each step.
set -uo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/dist/snapshots"; work="$(mktemp -d)"
mkdir -p "$out" "$work/Player.app/Contents/MacOS"
swiftc -O Tests/EndToEnd/Player.swift -o "$work/Player.app/Contents/MacOS/Player" &
swiftc Tests/EndToEnd/mouse.swift -o "$work/mouse" &
wait
cat > "$work/Player.app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.islet.testplayer</string>
<key>CFBundleExecutable</key><string>Player</string><key>CFBundleName</key><string>Player</string>
<key>CFBundlePackageType</key><string>APPL</string></dict></plist>
P
contents="$PWD/dist/Islet.app/Contents"
adapter() { /usr/bin/perl "$contents/Resources/mediaremote-adapter.pl" "$contents/Frameworks/MediaRemoteAdapter.framework" "$@"; }
shot() { screencapture -x "$out/$1.png"; }
notify() { swift -e "import Foundation; DistributedNotificationCenter.default().postNotificationName(.init(\"$1\"), object: nil, userInfo: nil, deliverImmediately: true)"; }

defaults write app.islet.notch welcomed -bool true
"$work/mouse" 500 500
open dist/Islet.app; sleep 3
open --stdout "$work/player.log" "$work/Player.app"; sleep 1.5
shot e2e-1-new-song; sleep 4
shot e2e-2-closed
echo "Now playing: $(adapter get --no-artwork | head -c 400)"
ps -o %cpu,rss -p "$(pgrep -x Islet)"
# The first run shows the sound permission prompt. The notch has to keep working behind it.
"$work/mouse" 571 355 click; sleep 3
echo "CPU with music, closed:"; top -l 3 -s 2 -pid "$(pgrep -x Islet)" -stats pid,cpu,mem | tail -1
shot e2e-2b-after-allow
"$work/mouse" 512 10; sleep 1.2; shot e2e-3-hover-open
echo "CPU with music, open:"; top -l 3 -s 2 -pid "$(pgrep -x Islet)" -stats pid,cpu,mem | tail -1
adapter send 4; sleep 1.5; shot e2e-4-next-song
"$work/mouse" 500 600; sleep 1.2; shot e2e-5-closed-again
notify com.apple.screenIsLocked; sleep 2; shot e2e-6-lock-card
notify com.apple.screenIsUnlocked; sleep 1; shot e2e-7-unlocked
echo "Player log:"; cat "$work/player.log"
pgrep -x Islet || { echo "Islet is not running"; exit 1; }

# Every look, over a colourful picture. "auto" also has to follow the Mac when it changes.
look() { # name, style, mode
    osascript -e 'tell application id "app.islet.notch" to quit'; sleep 1
    defaults write app.islet.notch look "$2"; defaults write app.islet.notch mode "$3"
    open dist/Islet.app; sleep 3
    "$work/mouse" 512 10; sleep 1.5; shot "look-$1-open"
    "$work/mouse" 500 600; sleep 1.2; shot "look-$1-closed"
}
dark_mac() { osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1" || echo "could not switch the Mac's appearance"; }
swift Tests/EndToEnd/wallpaper.swift "$work/wallpaper.png"; sleep 2
transparency() { # Cloud Macs start with Reduce Transparency on.
    defaults write com.apple.universalaccess reduceTransparency -bool "$1" || sudo defaults write "$HOME/Library/Preferences/com.apple.universalaccess" reduceTransparency -bool "$1"
    killall cfprefsd universalaccessd Dock SystemUIServer ControlCenter 2>/dev/null; sleep 4
    echo "Reduce Transparency: $(defaults read com.apple.universalaccess reduceTransparency), as apps see it: $(swift -e 'import AppKit; print(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)')"
}
lock() { notify com.apple.screenIsLocked; sleep 2; shot "look-$1-lock"; notify com.apple.screenIsUnlocked; }
dark_mac false
transparency true
look auto-reduced automatic system
transparency false
look auto automatic system; lock auto
echo "CPU on glass, closed:"; top -l 3 -s 2 -pid "$(pgrep -x Islet)" -stats pid,cpu,mem | tail -1
dark_mac true; sleep 2; shot look-auto-after-dark-closed
"$work/mouse" 512 10; sleep 1.5; shot look-auto-after-dark-open; "$work/mouse" 500 600
lock auto-after-dark
adapter send 2; sleep 7; shot look-paused-shows-the-time
adapter send 2; for i in 1 2 3 4 5 6; do shot "look-splitting-$i"; done
dark_mac false
look glass-dark glass dark
look solid-light solid light
look solid-dark solid dark
pgrep -x Islet || { echo "Islet is not running"; exit 1; }
pkill -x Player; sleep 6; shot look-resting-solid-dark
look resting-glass automatic system
# The time has to be readable whatever is behind it.
for grey in 0 1; do
    swift Tests/EndToEnd/wallpaper.swift "$work/grey-$grey.png" $grey; sleep 2
    shot "look-resting-on-$grey-light"; dark_mac true; sleep 2; shot "look-resting-on-$grey-dark"; dark_mac false
done
osascript -e 'tell application id "app.islet.notch" to quit' || pkill -x Islet
sleep 1; pgrep -fl mediaremote-adapter && { echo "helper left behind"; exit 1; }
exit 0
