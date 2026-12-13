#!/bin/zsh
set -eu

cd "${0:A:h}"
mkdir -p "$PWD/build"
stage=$(mktemp -d "$PWD/build/.wisteria.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
app="$stage/Wisteria.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -module-cache-path "$PWD/build/ModuleCache" -O -target "$(uname -m)-apple-macos15.0" Sources/*.swift -o "$app/Contents/MacOS/Wisteria"
cp Info.plist "$app/Contents/Info.plist"
cp Assets/Wisteria.icns "$app/Contents/Resources/Wisteria.icns"
codesign --force --sign - "$app"
if [[ -d "$PWD/build/Wisteria.app" ]]; then
    mv "$PWD/build/Wisteria.app" "$stage/previous.app"
fi
if ! mv "$app" "$PWD/build/Wisteria.app"; then
    if [[ -d "$stage/previous.app" ]]; then
        mv "$stage/previous.app" "$PWD/build/Wisteria.app"
    fi
    exit 1
fi
print "$PWD/build/Wisteria.app"
