#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/dist/snapshots"; w="$(mktemp -d)"; mkdir -p "$out"
swiftc Tests/Probe/probe.swift -o "$w/probe" && swiftc Tests/EndToEnd/wallpaper.swift -o "$w/wall" && swiftc Tests/EndToEnd/mouse.swift -o "$w/mouse" || exit 1
defaults write com.apple.universalaccess reduceTransparency -bool false || sudo defaults write "$HOME/Library/Preferences/com.apple.universalaccess" reduceTransparency -bool false
killall cfprefsd universalaccessd Dock SystemUIServer ControlCenter; sleep 4
"$w/probe" & p=$!
defaults write app.islet.notch welcomed -bool true
open dist/Islet.app; sleep 3
for dark in false true; do
  osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $dark"
  n=0
  for grey in 0 0.35 1 color; do
    "$w/wall" "$w/wall$dark$grey.png" $grey; sleep 4
    "$w/mouse" 500 700
    screencapture -x "$out/probe-$dark-$grey.png"
    "$w/mouse" 512 10; sleep 1.5; screencapture -x "$out/probe-$dark-$grey-open.png"; "$w/mouse" 500 700; sleep 1
  done
done
# Does the clock survive quick hovering?
for i in 1 2 3 4 5 6 7 8; do
  for t in 1 2 3 4 5 6; do "$w/mouse" 512 10; sleep 0.$((i+1)); "$w/mouse" 500 700; sleep 0.$i; done
  sleep 2; screencapture -x -R 256,0,512,60 "$out/hover-$i.png"
done
kill $p; osascript -e 'tell application id "app.islet.notch" to quit'
