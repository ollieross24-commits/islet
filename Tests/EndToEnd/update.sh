#!/bin/bash
# Installs an "older" copy of the built app and checks that it replaces itself with the published build.
# Usage: update.sh <release tag> <build number>. GH_TOKEN avoids GitHub's limit on anonymous checks.
set -uo pipefail
cd "$(dirname "$0")/../.."
tag="$1"; build="$2"
app=/Applications/Islet.app
support="$HOME/Library/Application Support/Islet"
version() { plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"; }
requirement() { codesign -d -r- "$app" 2>&1 | grep designated; }
fail() {
    echo "FAILED: $1"; codesign -dvv "$app" 2>&1; ls -laR "$support" | head -40
    log show --last 5m --style compact --predicate 'process == "Islet" AND eventMessage CONTAINS "Islet could not"' | tail -5
    exit 1
}
quit() { osascript -e 'tell application id "app.islet.notch" to quit' 2>/dev/null; sleep 2; pkill -x Islet; sleep 1; }
install_old() {
    quit; rm -rf "$app"; ditto dist/Islet.app "$app"
    plutil -replace CFBundleVersion -string "$1" "$app/Contents/Info.plist"
    codesign --force --sign - "$app"
    defaults delete app.islet.notch lastBuild 2>/dev/null
}
wait_for() { # seconds, command
    for _ in $(seq "$1"); do eval "$2" && return 0; sleep 1; done; return 1
}

defaults write app.islet.notch welcomed -bool true
defaults write app.islet.notch updateTag "$tag"
rm -rf "$support"; mkdir -p "$support"

echo "== A fresh install signs itself and keeps running"
defaults write app.islet.notch autoUpdate -bool false
install_old 1; open "$app"
wait_for 40 '! codesign -dv "$app" 2>&1 | grep -q Signature=adhoc && pgrep -x Islet >/dev/null && [ -e "$support/started" ]' || fail "no lasting signature"
first="$(requirement)"; echo "$first"
[ "$(version)" = 1 ] || fail "updated while automatic updates were off"

echo "== It updates itself"
quit; (umask 077; printf '%s' "$GH_TOKEN" > "$support/update-key"); defaults write app.islet.notch autoUpdate -bool true; open "$app"
wait_for 90 '[ "$(version 2>/dev/null)" = "$build" ]' || fail "did not update"
wait_for 40 '[ ! -e "$support/Previous.app" ] && pgrep -x Islet >/dev/null' || fail "the new build did not start"
second="$(requirement)"; echo "$second"
[ "$first" = "$second" ] || fail "the signature changed, so macOS would ask for permissions again"
codesign --verify --deep --strict "$app" || fail "broken signature"
sleep 5; pgrep -x Islet >/dev/null || fail "Islet stopped"
[ "$(pgrep -x Islet | wc -l)" -eq 1 ] || fail "more than one copy is running"

echo "== It never goes back to an older build"
install_old $((build + 1)); open "$app"; sleep 25
[ "$(version)" = $((build + 1)) ] || fail "went back to an older build"
[ "$(requirement)" = "$first" ] || fail "a manual install got a different signature"

echo "== A build that can't start is rolled back"
quit; rm -rf "$app" "$support/started"; ditto dist/Islet.app "$app"
broken="$(mktemp -d)/Islet.app"; ditto dist/Islet.app "$broken"
printf '#!/bin/sh\nexit 1\n' > "$broken/Contents/MacOS/Islet"; codesign --force --sign - "$broken"
script="$(sed -n '/let script = """/,/^        """$/p' Sources/Islet/Services/UpdateInstaller.swift | sed '1d;$d')"
/bin/sh -c "$script" islet-update 999999 "$app" "$broken" "$support/Previous.app" "$support/started" 777 app.islet.notch
wait_for 20 'pgrep -x Islet >/dev/null' || fail "the old copy did not come back"
[ "$(version)" = "$build" ] || fail "wrong copy after rolling back"
[ "$(defaults read app.islet.notch skippedBuild)" = 777 ] || fail "the broken build is not skipped"

quit; rm -rf "$app" "$support"
echo "All update checks passed"
