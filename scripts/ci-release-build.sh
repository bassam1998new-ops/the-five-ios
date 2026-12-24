#!/usr/bin/env bash
# The unsigned release configuration must build, carry its privacy manifest and hold no preview data.
set -euo pipefail

cd "$(dirname "$0")/.."
data="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/five-ios-release.XXXXXX")"
xcodebuild -project AppShell/AppShell.xcodeproj -scheme AppShell -configuration Release \
    -destination "generic/platform=iOS" -derivedDataPath "$data" \
    -clonedSourcePackagesDirPath "$HOME/five-ios-packages" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
    -skipPackagePluginValidation -quiet build

app="$data/Build/Products/Release-iphoneos/AppShell.app"
test -f "$app/PrivacyInfo.xcprivacy"
if grep -rqa "preview.example.invalid" "$app"; then
    echo "The preview server must not be in a release build." >&2
    exit 1
fi
for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -extract "$key" raw "$app/Info.plist"
done
echo "Release configuration builds unsigned, with its privacy manifest and without the preview server."
