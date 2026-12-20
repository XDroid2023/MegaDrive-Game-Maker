#!/bin/bash
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d "$PWD/build.XXXXXX")
app="$work/MegaPack.app"
res="$app/Contents/Resources"
template="$res/PlayerTemplate"
mkdir -p "$app/Contents/MacOS" "$template"/{Resources,MacOS,Frameworks} "$work/Icon.iconset"
(cd "$work" && swift ../Icon.swift && iconutil -c icns Icon.iconset)
cp "$work/Icon.icns" Artwork.json Artwork-LICENSE.txt "$res/"
cp "$work/Icon.icns" Genesis-Plus-GX-LICENSE.txt "$template/Resources/"
cp Genesis.dylib "$template/Frameworks/"
codesign -fs - "$template/Frameworks/Genesis.dylib"
clang -arch x86_64 -arch arm64 -mmacosx-version-min=13.0 -O2 -fobjc-arc Player.m Genesis.dylib \
    -framework Cocoa -framework AVFoundation -framework QuartzCore -Wl,-headerpad_max_install_names -o "$template/MacOS/Player"
install_name_tool -change genesis_plus_gx_libretro.dylib @executable_path/../Frameworks/Genesis.dylib "$template/MacOS/Player"
codesign -fs - "$template/MacOS/Player"
for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos13.0" Converter.swift Console.swift Package.swift Artwork.swift -o "$work/$arch" &
    if [ "$arch" = arm64 ]; then arm=$!; else intel=$!; fi
done
wait "$arm"
wait "$intel"
lipo -create "$work/arm64" "$work/x86_64" -output "$app/Contents/MacOS/MegaPack"
cat > "$app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MegaPack</string>
<key>CFBundleName</key><string>MegaPack</string>
<key>CFBundleIconFile</key><string>Icon</string>
<key>CFBundleIdentifier</key><string>local.megapack.converter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.6</string>
<key>CFBundleVersion</key><string>7</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
EOF
codesign -fs - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
