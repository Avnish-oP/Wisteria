#!/bin/zsh
set -eu

cd "${0:A:h}"
app="$PWD/build/Wisteria.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -module-cache-path "$PWD/build/ModuleCache" -O -target "$(uname -m)-apple-macos15.0" Sources/*.swift -o "$app/Contents/MacOS/Wisteria"
cp Info.plist "$app/Contents/Info.plist"
cp '../Wisteria Design/Flame Hashira/Rengoku Wallpaper.png' "$app/Contents/Resources/Ember.png"
cp Assets/Wisteria.icns "$app/Contents/Resources/Wisteria.icns"
codesign --force --sign - "$app"
print "$app"
