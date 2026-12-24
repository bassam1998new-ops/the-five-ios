#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
temp="$(mktemp -d "$RUNNER_TEMP/journey-review.XXXXXX")"
out="$RUNNER_TEMP/connected-native-review"
sha="$(git rev-parse HEAD)"
test "$sha" = "$GITHUB_SHA"
xcodebuild -version

# The disposable CI Mac must expose the actual software keyboard.
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool NO
xcrun simctl list devices available -j > "$temp/devices.json"
selection="$(python3 qa-combined/select.py select "$temp/devices.json")"
IFS=$'\t' read -r runtime name udid state <<< "$selection"
echo "Synthetic connected journey: $sha | $name | $runtime"
if [[ "$state" == Shutdown ]]; then
    xcrun simctl boot "$udid"
fi
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time 9:41 || true

common=(
    -project AppShell/AppShell.xcodeproj
    -scheme AppShell
    -configuration Debug
    -destination "platform=iOS Simulator,id=$udid"
    -derivedDataPath "$temp/build"
    CODE_SIGNING_ALLOWED=NO
    SENTRY_DSN=
    POSTHOG_PROJECT_KEY=
    POSTHOG_HOST=
)
xcodebuild -quiet "${common[@]}" build-for-testing
echo "build_ok=true" >> "$GITHUB_OUTPUT"

result="$temp/Journey.xcresult"
native_exit=0
xcodebuild -quiet "${common[@]}" \
    -parallel-testing-enabled NO \
    -only-testing:AppShellUITests/AppShellJourneyTests \
    -resultBundlePath "$result" \
    test-without-building || native_exit=$?

if [[ ! -d "$result" ]]; then
    echo "No native result bundle; no visual evidence."
    exit 1
fi
xcrun xcresulttool get test-results summary --path "$result" > "$temp/summary.json" || printf '{}\n' > "$temp/summary.json"
xcrun xcresulttool export attachments --path "$result" --output-path "$temp/export"
export_exit=0
python3 qa-journey/export.py "$temp/export" "$out" "$temp/summary.json" "$sha" "$name" "$runtime" "$native_exit" || export_exit=$?
if [[ "$export_exit" -eq 0 || "$export_exit" -eq 2 ]]; then
    echo "export_ready=true" >> "$GITHUB_OUTPUT"
    if [[ "$export_exit" -eq 0 ]]; then
        echo "Both native journeys passed, all readiness/blank guards and 22 named checkpoints passed." >> "$GITHUB_STEP_SUMMARY"
    else
        echo "PARTIAL review evidence only. Native test or exact checkpoint validation failed." >> "$GITHUB_STEP_SUMMARY"
    fi
fi
if [[ "$native_exit" -ne 0 ]]; then
    exit "$native_exit"
fi
exit "$export_exit"
