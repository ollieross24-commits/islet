#!/bin/bash
# Builds Islet on this Mac, puts it in Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! xcode-select -p >/dev/null 2>&1; then
    echo "Apple's command line tools are needed first. Click Install in the window that opens, then run this again."
    xcode-select --install
    exit 1
fi
scripts/build-app.sh
osascript -e 'tell application id "app.islet.notch" to quit' >/dev/null 2>&1 || true
sleep 1
rm -rf /Applications/Islet.app
ditto dist/Islet.app /Applications/Islet.app
open /Applications/Islet.app
