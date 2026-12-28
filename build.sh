#!/bin/zsh
# Builds build/Clean Storage.app. Needs only the Xcode command line tools.
set -e
cd "${0:h}"
app="build/Clean Storage.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -O -wmo -swift-version 5 -target arm64-apple-macosx15.0 -parse-as-library Sources/Core/*.swift Sources/App/*.swift -o "$app/MacOS/CleanStorage"
cp Resources/Info.plist "$app/Info.plist"
cp Resources/AppIcon.icns Resources/*.ttf Resources/Phosphor-LICENSE.txt "$app/Resources/"
codesign --force --sign - "build/Clean Storage.app"
echo "Built build/Clean Storage.app"
