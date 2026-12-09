#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p .build
app=".build/Loop.app"
menu="$app/Contents/Helpers/Loop Menu.app"
capture="$app/Contents/Helpers/Loop Capture.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Sounds" "$menu/Contents/MacOS" "$capture/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/MenuInfo.plist "$menu/Contents/Info.plist"
cp Resources/CaptureInfo.plist "$capture/Contents/Info.plist"
cp Resources/Sounds/*.wav "$app/Contents/Resources/Sounds/"

flags=(
    -arch arm64 -arch x86_64 -mmacosx-version-min=13.0
    -fobjc-arc -O2 -Wall -Wextra -Werror -Wno-unused-parameter -Wno-deprecated-declarations
)

xcrun clang "${flags[@]}" -framework Cocoa -framework AudioToolbox -framework Carbon \
    Sources/main.m Sources/LoopBackground.m Sources/LoopGuard.m Sources/LoopAudio.m Sources/LoopChannel.m Sources/LoopPlayback.m \
    -o "$app/Contents/MacOS/Loop"

xcrun clang "${flags[@]}" -framework Cocoa -framework QuartzCore -framework UniformTypeIdentifiers \
    Sources/LoopPanel.m Sources/LoopSettings.m Sources/LoopChannel.m \
    -o "$menu/Contents/MacOS/Loop Menu"

xcrun clang "${flags[@]}" -framework Cocoa -framework ScreenCaptureKit \
    Sources/LoopCapture.m Sources/LoopCaptureSource.m -o "$capture/Contents/MacOS/Loop Capture"

/usr/bin/strip -x "$app/Contents/MacOS/Loop" "$menu/Contents/MacOS/Loop Menu" "$capture/Contents/MacOS/Loop Capture"
/usr/bin/codesign --force --sign - "$menu"
/usr/bin/codesign --force --sign - "$capture"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/ditto "$app" Loop.app
printf '%s\n' "$PWD/Loop.app"
