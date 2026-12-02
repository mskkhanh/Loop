#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p .build
app=".build/Loop.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Sounds"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Sounds/*.wav "$app/Contents/Resources/Sounds/"

xcrun clang \
    -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
    -fobjc-arc -O2 -Wall -Wextra -Werror -Wno-unused-parameter -Wno-deprecated-declarations \
    -framework Cocoa -framework AudioToolbox -framework UniformTypeIdentifiers \
    Sources/main.m Sources/LoopAudio.m Sources/LoopChannel.m Sources/LoopPanel.m Sources/LoopPlayback.m \
    -o "$app/Contents/MacOS/Loop"

/usr/bin/strip -x "$app/Contents/MacOS/Loop"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/ditto "$app" Loop.app
printf '%s\n' "$PWD/Loop.app"
