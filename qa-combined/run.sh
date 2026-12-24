#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
temp="$(mktemp -d "$RUNNER_TEMP/combined-gallery.XXXXXX")"
out="$RUNNER_TEMP/combined-native-review"
mkdir -p "$out"
sha="$(git rev-parse HEAD)"
test "$sha" = "$GITHUB_SHA"
xcodebuild -version
xcrun simctl list devices available -j > "$temp/devices.json"
selection="$(python3 qa-combined/select.py select "$temp/devices.json")"
IFS=$'\t' read -r runtime name udid state <<< "$selection"
echo "Native synthetic preview build: $sha | $name | $runtime"
if [[ "$state" == Shutdown ]]; then
    xcrun simctl boot "$udid"
fi
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time 9:41 || true

# One unsigned build, no release signing or analytics credentials.
xcodebuild -quiet -project AppShell/AppShell.xcodeproj -scheme AppShell \
    -configuration Debug -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath "$temp/build" \
    CODE_SIGNING_ALLOWED=NO SENTRY_DSN= POSTHOG_PROJECT_KEY= POSTHOG_HOST= build
app="$temp/build/Build/Products/Debug-iphonesimulator/AppShell.app"
test -d "$app"
xcrun simctl install "$udid" "$app"

python3 qa-combined/captures.py plan > "$temp/plan.tsv"
while IFS=$'\t' read -r group scenario lang theme; do
    launch="$(xcrun simctl launch --terminate-running-process "$udid" space.thefive.app \
        --component-group "$group" --component-scenario "$scenario" \
        --locale "$lang" --appearance "$theme")"
    echo "$group/$scenario $lang/$theme: $launch"
    pid="${launch##*: }"
    [[ "$pid" =~ ^[0-9]+$ ]]
    # Static launched scenes: give the native navigation/sheet animation time to settle.
    sleep 4
    kill -0 "$pid"
    xcrun simctl io "$udid" screenshot "$out/$group-$scenario-$lang-$theme.png"
done < "$temp/plan.tsv"
python3 qa-combined/captures.py verify "$out" "$sha" "$name" "$runtime"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    printf '%s\n' "Native synthetic gallery: $sha | $name | $runtime" \
        "6 corrected PNGs validated. Review-only, not a signed build or visual approval." >> "$GITHUB_STEP_SUMMARY"
fi
