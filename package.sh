#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/modules
if [[ ! -f build/art/3.jpg || Art/Paint.cpp -nt build/art/3.jpg || "${1:-}" == "--clean-art" ]]; then
    bash Art/render.sh
fi
flags=(-target arm64-apple-macos14 -swift-version 5 -module-cache-path build/modules -O -whole-module-optimization -parse-as-library)
swiftc "${flags[@]}" Art/Icon.swift -o build/icon
build/icon
mkdir -p build/Screenery.iconset
for n in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ $scale == 2 ]]; then suffix=@2x; fi
        sips -Z $((n*scale)) build/icon.png --out "build/Screenery.iconset/icon_${n}x${n}$suffix.png" >/dev/null
    done
done
iconutil -c icns build/Screenery.iconset
app=build/Screenery.app/Contents
saver="$app/Resources/Screenery.saver/Contents"
player="$app/Helpers/Screenery Player.app/Contents"
mkdir -p "$player/MacOS"
cp Player/Info.plist "$player/"
for bundle in "$app" "$saver"; do
    mkdir -p "$bundle/MacOS" "$bundle/Resources"
    cp build/art/{0,1,2,3}.jpg "$bundle/Resources/"
done
cp build/Screenery.icns "$app/Resources/"
cp App/Info.plist "$app/"
cp Saver/Info.plist "$saver/"
sips -Z 200 build/art/0.jpg --out "$saver/Resources/thumbnail.jpg" >/dev/null
swiftc "${flags[@]}" -module-name ScreenerySaverKit -Xlinker -bundle Shared/*.swift Saver/*.swift -o "$saver/MacOS/ScreenerySaver"
swiftc "${flags[@]}" -module-name ScreeneryPlayer -D SCREENERY_PLAYER Shared/*.swift Playback/*.swift App/Desktop.swift Player/*.swift -o "$player/MacOS/Screenery Player"
swiftc "${flags[@]}" -module-name Screenery Shared/*.swift Playback/*.swift App/*.swift -o "$app/MacOS/Screenery"
codesign -fs - "$app/Resources/Screenery.saver"
codesign -fs - "$app/Helpers/Screenery Player.app"
codesign -fs - build/Screenery.app
codesign -v --strict --deep build/Screenery.app
ditto -c -k --keepParent build/Screenery.app build/Screenery-macOS-arm64.zip
