#!/bin/bash
# Builds CarPhone.ipa and a simulator copy, on a Mac with Xcode.
set -euo pipefail; cd "$(dirname "$0")"; rm -rf out; mkdir -p out/Payload/CarPhone.app out/sim/CarPhone.app
make() { xcrun -sdk "$1" swiftc -O -swift-version 5 -target "$2" $4 App.swift Link.swift -parse-as-library -o "$3/CarPhone"; cp Info.plist web/* "$3/"; xcrun actool Assets.xcassets --compile "$3" --platform "$1" --minimum-deployment-target 15.0 --target-device iphone --target-device ipad --app-icon AppIcon --output-partial-info-plist out/icon.plist > /dev/null; /usr/libexec/PlistBuddy -c "Merge out/icon.plist" "$3/Info.plist"; plutil -convert binary1 "$3/Info.plist"; }
make iphoneos arm64-apple-ios15.0 out/Payload/CarPhone.app ""
make iphonesimulator arm64-apple-ios15.0-simulator out/sim/CarPhone.app "-D SIMTEST"; codesign -s - out/sim/CarPhone.app
V=$(xcrun --sdk iphoneos --show-sdk-version); for k in "DTPlatformName string iphoneos" "DTSDKName string iphoneos$V" "DTPlatformVersion string $V"; do /usr/libexec/PlistBuddy -c "Add :$k" out/Payload/CarPhone.app/Info.plist; done
/usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms array" -c "Add :CFBundleSupportedPlatforms:0 string iPhoneOS" out/Payload/CarPhone.app/Info.plist
codesign --force -s - --timestamp=none out/Payload/CarPhone.app # ad-hoc, no account; the installer signs it again with his own
plutil -p out/Payload/CarPhone.app/Info.plist; lipo -info out/Payload/CarPhone.app/CarPhone
(cd out && zip -qry CarPhone.ipa Payload)
