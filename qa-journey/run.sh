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
# Light launcher evidence is optional, and only valid after system mode verification.
launcher_light_ready=false
if xcrun simctl ui "$udid" appearance light &&
    [[ "$(xcrun simctl ui "$udid" appearance | tr -d '\r\n')" == light ]]; then
    launcher_light_ready=true
else
    echo "Native light launcher appearance was not verified; optional launcher proof remains held."
fi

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

# Seed and verify the *simulator's* public system clipboard, not the test-runner process.
# Mixed decimal digits must normalize to the exact six-digit synthetic fixture in both locales.
fixture='2٤6٨1٠'
clipboard_ready=false
if xcrun simctl help pbcopy >/dev/null && printf '%s' "$fixture" | xcrun simctl pbcopy "$udid" &&
    [[ "$(xcrun simctl pbpaste "$udid")" == "$fixture" ]]; then
    clipboard_ready=true
    trap 'printf "" | xcrun simctl pbcopy "$udid" >/dev/null 2>&1 || true' EXIT
else
    # Keep the independent fixture-flow tests running, but never report complete
    # native auth evidence when system clipboard setup was not verified.
    echo "System clipboard fixture round-trip failed; strict native auth evidence will remain incomplete."
fi

# Typed auth and connected flow always run. Native paste requires a positively
# verified simulator clipboard. Absence is a blocking proof gap, not a pass.
tests=(
    -only-testing:AppShellUITests/AppShellJourneyTests/testEnglishAuthControls
    -only-testing:AppShellUITests/AppShellJourneyTests/testArabicAuthControls
    -only-testing:AppShellUITests/AppShellJourneyTests/testEnglishJourney
    -only-testing:AppShellUITests/AppShellJourneyTests/testArabicJourney
)
if [[ "$clipboard_ready" == true ]]; then
    tests+=(
        -only-testing:AppShellUITests/AppShellJourneyTests/testEnglishPasteControls
        -only-testing:AppShellUITests/AppShellJourneyTests/testArabicPasteControls
    )
else
    echo "BLOCKED: both native PasteButton tests unselected; system clipboard did not round-trip."
fi
result="$temp/Journey.xcresult"
native_exit=0
xcodebuild -quiet "${common[@]}" \
    -parallel-testing-enabled NO \
    "${tests[@]}" \
    -resultBundlePath "$result" \
    test-without-building || native_exit=$?

if [[ ! -d "$result" ]]; then
    echo "No native result bundle; no visual evidence."
    exit 1
fi
xcrun xcresulttool get test-results summary --path "$result" > "$temp/summary.json" || printf '{}\n' > "$temp/summary.json"
# Preserve exact failures in stdout and the bounded artifact, rather than relying on quiet
# xcodebuild or exporting an entire .xcresult. All test inputs are synthetic.
xcrun xcresulttool get test-results tests --path "$result" > "$temp/tests.json" || printf '{}\n' > "$temp/tests.json"
xcrun xcresulttool export attachments --path "$result" --output-path "$temp/export"
export_exit=0
python3 qa-journey/export.py "$temp/export" "$out" "$temp/summary.json" "$temp/tests.json" "$sha" "$name" "$runtime" "$native_exit" "$clipboard_ready" "$launcher_light_ready" || export_exit=$?
if [[ "$export_exit" -eq 0 || "$export_exit" -eq 2 ]]; then
    echo "export_ready=true" >> "$GITHUB_OUTPUT"
    if [[ "$export_exit" -eq 0 ]]; then
        echo "All six native tests (typed OTP, native PasteButton, connected demo journey in EN/AR), readiness/blank guards and 22 named checkpoints passed." >> "$GITHUB_STEP_SUMMARY"
    else
        echo "PARTIAL review evidence only. Native test or exact checkpoint validation failed." >> "$GITHUB_STEP_SUMMARY"
        if [[ "$clipboard_ready" != true ]]; then
            echo "BLOCKED (not passed): EN/AR native PasteButton; simulator clipboard round-trip unverified." >> "$GITHUB_STEP_SUMMARY"
        fi
    fi
fi
if [[ "$native_exit" -ne 0 ]]; then
    exit "$native_exit"
fi
exit "$export_exit"
