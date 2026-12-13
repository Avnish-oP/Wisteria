#!/bin/zsh
set -eu

cd "${0:A:h}"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
name="Wisteria-${version}-macOS-$(uname -m).dmg"

./build.sh
codesign --verify --strict build/Wisteria.app
mkdir -p build/release
stage=$(mktemp -d "$PWD/build/.dmg.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/contents"
ditto build/Wisteria.app "$stage/contents/Wisteria.app"
ln -s /Applications "$stage/contents/Applications"
hdiutil create -fs HFS+ -format UDZO -volname "Wisteria $version" \
    -srcfolder "$stage/contents" "$stage/$name"
hdiutil verify "$stage/$name"
mv "$stage/$name" "build/release/$name"
(
    cd build/release
    shasum -a 256 "$name" > "$name.sha256"
)
print "$PWD/build/release/$name"
