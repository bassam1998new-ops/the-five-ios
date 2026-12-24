#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
qa_root="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/five-ios-qa.XXXXXX")"
sha="$(git rev-parse HEAD)"
if [[ -n "${GITHUB_SHA:-}" && "$sha" != "$GITHUB_SHA" ]]; then
    echo "Checked-out commit does not match the CI event SHA." >&2
    exit 1
fi

summary() {
    printf '%s\n' "$1"
    if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
        printf '%s\n' "$1" >> "$GITHUB_STEP_SUMMARY"
    fi
}
stage="select simulator"
trap 'status=$?; if [[ "$status" -ne 0 ]]; then summary "Simulator QA failed at: $stage (exit $status)."; fi' EXIT
summary "### Unsigned, synthetic AppShell simulator QA"
summary "Checkout SHA: $sha"
summary "PR head SHA: ${PR_HEAD_SHA:-$sha}"
summary "$(xcodebuild -version | paste -sd ' ' -)"

xcrun simctl list devices available -j > "$qa_root/devices.json"
selection="$(python3 scripts/simulator_evidence.py select "$qa_root/devices.json")"
IFS=$'\t' read -r runtime name udid state <<< "$selection"
summary "Destination: $name | $runtime | $udid"

stage="boot simulator"
if [[ "$state" == "Shutdown" ]]; then
    xcrun simctl boot "$udid"
fi
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time 9:41

stage="build for testing"
common=(
    -project AppShell/AppShell.xcodeproj
    -scheme AppShell
    -configuration Debug
    -destination "platform=iOS Simulator,id=$udid"
    -derivedDataPath "$qa_root/DerivedData"
    CODE_SIGNING_ALLOWED=NO
    SENTRY_DSN=
    POSTHOG_PROJECT_KEY=
    POSTHOG_HOST=
)
# Retain staging's existing noninteractive build flag for the pinned
# OpenAPI generator plugin; the plugin still runs and must compile successfully.
xcodebuild "${common[@]}" -skipPackagePluginValidation build-for-testing

stage="verify compiled employee journey catalog"
app="$qa_root/DerivedData/Build/Products/Debug-iphonesimulator/AppShell.app"
for lang in en ar; do
    catalog="$(find "$app" -path "*/$lang.lproj/EmployeeJourney.strings" -type f -print -quit)"
    test -n "$catalog"
    plutil -lint "$catalog"
    plutil -convert xml1 -o "$qa_root/$lang.plist" "$catalog"
    summary "$(python3 scripts/employee_journey_evidence.py catalog \
        Packages/DesignSystem/Sources/DesignSystem/Resources/EmployeeJourney.xcstrings \
        "$qa_root/$lang.plist" "$lang")"
done

stage="install and launch app"
app="$qa_root/DerivedData/Build/Products/Debug-iphonesimulator/AppShell.app"
test -d "$app"
xcrun simctl install "$udid" "$app"
xcrun simctl launch "$udid" space.thefive.app
xcrun simctl terminate "$udid" space.thefive.app
summary "Simulator boot, app installation and process launch passed."

stage="run XCTest shell and approved design smoke"
result="$qa_root/Smoke.xcresult"
set +e
xcodebuild "${common[@]}" \
    -parallel-testing-enabled NO \
    -only-testing:AppShellUITests/AppShellSmokeTests \
    -only-testing:AppShellUITests/EmployeeJourneyUITests \
    -resultBundlePath "$result" \
    test-without-building
native_exit=$?
set -e

stage="verify XCTest result bundle"
xcrun xcresulttool get test-results summary --path "$result" > "$qa_root/result.json"
set +e
result_summary="$(python3 scripts/simulator_evidence.py verify "$qa_root/result.json" 7 2>&1)"
result_exit=$?
set -e
summary "$result_summary"
summary "Scope: foreground shell, native English/Arabic product selection, status-area pixel stability, multiline draft and keyboard controls; synthetic employee auth/MFA, Home, read-only Leave, sign-out and account isolation. Live authority, live data, other iOS versions, physical devices and signing remain unverified."
# Never upload result bundles, generic attachments or diagnostics. On a failure,
# the exact synthetic checkpoint set may be partial and the original test gate still fails.
if [[ "${PUBLIC_JOURNEY_EVIDENCE:-false}" == "true" ]]; then
    stage="validate bounded synthetic employee screenshots"
    xcrun xcresulttool export attachments --path "$result" --output-path "$qa_root/attachments"
    set +e
    python3 scripts/employee_journey_evidence.py export "$qa_root/attachments" \
        "${RUNNER_TEMP:?runner temp required}/employee-journey-previews" "$qa_root/result.json" \
        "$sha" "$name" "$runtime" "$native_exit"
    evidence_exit=$?
    set -e
    if [[ "$evidence_exit" -ne 0 ]]; then exit "$evidence_exit"; fi
fi
stage="require exact native test pass"
[[ "$native_exit" -eq 0 && "$result_exit" -eq 0 ]]
