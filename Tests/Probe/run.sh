#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/dist/snapshots"; w="$(mktemp -d)"; mkdir -p "$out" "$w/old" "$w/Player.app/Contents/MacOS"
swiftc Tests/Probe/probe.swift -o "$w/probe" & swiftc Tests/EndToEnd/wallpaper.swift -o "$w/wall" & swiftc Tests/EndToEnd/mouse.swift -o "$w/mouse" &
swiftc -O Tests/EndToEnd/Player.swift -o "$w/Player.app/Contents/MacOS/Player" &
wait
cat > "$w/Player.app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.islet.testplayer</string>
<key>CFBundleExecutable</key><string>Player</string><key>CFBundleName</key><string>Player</string>
<key>CFBundlePackageType</key><string>APPL</string></dict></plist>
P
curl -sL https://github.com/ollieross24-commits/islet/releases/download/preview/Islet.zip -o "$w/old.zip"; ditto -x -k "$w/old.zip" "$w/old"
contents="$PWD/dist/Islet.app/Contents"
adapter() { /usr/bin/perl "$contents/Resources/mediaremote-adapter.pl" "$contents/Frameworks/MediaRemoteAdapter.framework" "$@"; }
top() { screencapture -x -R 192,0,640,"${2:-60}" "$out/$1.png"; }
quit() { osascript -e 'tell application id "app.islet.notch" to quit'; sleep 1; }
defaults write com.apple.universalaccess reduceTransparency -bool false || sudo defaults write "$HOME/Library/Preferences/com.apple.universalaccess" reduceTransparency -bool false
killall cfprefsd universalaccessd Dock SystemUIServer ControlCenter; sleep 4
defaults write app.islet.notch welcomed -bool true
defaults write app.islet.notch liveWaves -bool false
"$w/probe" & p=$!
for dark in false true; do
  osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $dark"
  for grey in 0 0.35 1 color; do
    "$w/wall" "$w/wall$dark$grey.png" $grey; sleep 3
    "$w/mouse" 500 700; screencapture -x "$out/probe-$dark-$grey.png"
    for v in old new; do
      [ $v = old ] && open "$w/old/Islet.app" || open dist/Islet.app
      sleep 2.5; top "$v-$dark-$grey"
      "$w/mouse" 512 10; sleep 1.3; top "$v-$dark-$grey-open" 260; "$w/mouse" 500 700; sleep 0.7
      quit
    done
  done
done
kill $p
for v in old new; do
  [ $v = old ] && open "$w/old/Islet.app" || open dist/Islet.app
  sleep 3
  for i in 1 2 4 6; do
    for t in 1 2 3 4 5; do "$w/mouse" 512 10; sleep 0.$((i+1)); "$w/mouse" 500 700; sleep 0.$i; done
    sleep 1.5; top "$v-hover-$i"
  done
  open "$w/Player.app"; sleep 6; top "$v-play-1playing"
  adapter send 2; sleep 2; top "$v-play-2paused-2s"; sleep 5; top "$v-play-3paused-7s"
  adapter send 2; sleep 2; adapter send 2; sleep 1; adapter send 2; sleep 1; adapter send 2; sleep 7; top "$v-play-4paused-again"
  adapter send 2; sleep 2; "$w/mouse" 512 10; sleep 1; adapter send 2; sleep 6; "$w/mouse" 500 700; sleep 2; top "$v-play-5paused-while-open"
  pkill -x Player; sleep 6; top "$v-play-6quit"
  quit
done
exit 0
