#!/usr/bin/env bash
# The unsigned release configuration must build, carry its privacy manifest and hold no preview data.
set -euo pipefail

cd "$(dirname "$0")/.."
data="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/five-ios-release.XXXXXX")"
# The iOS destination selects the device SDK/architecture. Do not force that architecture
# onto host SwiftPM build tools, which must run on the Mac doing the build.
echo "Building unsigned iOS device Release on host $(uname -m)."
xcodebuild -project AppShell/AppShell.xcodeproj -scheme AppShell -configuration Release \
    -destination "generic/platform=iOS" -derivedDataPath "$data" \
    -clonedSourcePackagesDirPath "$HOME/five-ios-packages" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
    -skipPackagePluginValidation -quiet build

app="$data/Build/Products/Release-iphoneos/AppShell.app"
test -f "$app/PrivacyInfo.xcprivacy"
executable="$(plutil -extract CFBundleExecutable raw "$app/Info.plist")"
architectures="$(xcrun lipo -archs "$app/$executable")"
platform="$(plutil -extract DTPlatformName raw "$app/Info.plist")"
sdk="$(plutil -extract DTSDKName raw "$app/Info.plist")"
if [ "$architectures" != arm64 ] || [ "$platform" != iphoneos ] || [[ "$sdk" != iphoneos[0-9]* ]]; then
    echo "Expected an arm64 iOS device app, got architecture=$architectures platform=$platform SDK=$sdk." >&2
    exit 1
fi
echo "Verified device architecture=$architectures platform=$platform SDK=$sdk."
if grep -rqa "preview.example.invalid" "$app"; then
    echo "The preview server must not be in a release build." >&2
    exit 1
fi
for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -extract "$key" raw "$app/Info.plist"
done
echo "Release configuration builds unsigned, with its privacy manifest and without the preview server."
