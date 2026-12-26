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
# The UI tests run in two halves, side by side on two machines. Without a part everything runs.
part="${QA_PART:-}"
tour="AppShell/UITests/PageTourUITests.swift"
case "$part" in
    "") selected=(); test_files=(AppShell/UnitTests AppShell/UITests) ;;
    pages) selected=(-only-testing:AppShellUITests/PageTourUITests); test_files=("$tour") ;;
    journeys)
        selected=(-skip-testing:AppShellUITests/PageTourUITests)
        test_files=()
        while IFS= read -r file; do test_files+=("$file"); done \
            < <(find AppShell/UnitTests AppShell/UITests -name '*.swift' ! -path "$tour")
        ;;
    *) echo "Unknown QA_PART: $part" >&2; exit 1 ;;
esac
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
    -clonedSourcePackagesDirPath "$HOME/five-ios-packages"
    CODE_SIGNING_ALLOWED=NO
    # One architecture and no index: the build tools are otherwise compiled twice.
    ONLY_ACTIVE_ARCH=YES
    "ARCHS=$(uname -m)"
    COMPILER_INDEX_STORE_ENABLE=NO
    SENTRY_DSN=
    POSTHOG_PROJECT_KEY=
    POSTHOG_HOST=
)
# Retain staging's existing noninteractive build flag for the pinned
# OpenAPI generator plugin; the plugin still runs and must compile successfully.
xcodebuild "${common[@]}" -skipPackagePluginValidation -quiet build-for-testing
summary "Built for testing after $((SECONDS / 60)) minutes."

stage="verify compiled feature catalogs"
app="$qa_root/DerivedData/Build/Products/Debug-iphonesimulator/AppShell.app"
resources="Packages/DesignSystem/Sources/DesignSystem/Resources"
for source in "$resources"/*.xcstrings; do
    table="$(basename "$source" .xcstrings)"
    for lang in en ar; do
        # The app's own copy; the test bundle inside the app carries another one.
        catalog="$app/DesignSystem_DesignSystem.bundle/$lang.lproj/$table.strings"
        plutil -lint "$catalog"
        plutil -convert xml1 -o "$qa_root/$table-$lang.plist" "$catalog"
        summary "$(python3 scripts/app_evidence.py catalog \
            "$source" "$qa_root/$table-$lang.plist" "$lang")"
    done
done

stage="install and launch app"
app="$qa_root/DerivedData/Build/Products/Debug-iphonesimulator/AppShell.app"
test -d "$app"
xcrun simctl install "$udid" "$app"
xcrun simctl launch "$udid" space.thefive.app
xcrun simctl terminate "$udid" space.thefive.app
summary "Simulator boot, app installation and process launch passed."

stage="run unit and UI tests"
result="$qa_root/Smoke.xcresult"
# Every test function in the app's own targets must run; a lost file cannot pass quietly.
minimum_tests="$(grep -rhE '@Test|func test[A-Z]' "${test_files[@]}" | wc -l | tr -d ' ')"
set +e
xcodebuild "${common[@]}" \
    -parallel-testing-enabled NO \
    ${selected[@]+"${selected[@]}"} \
    -resultBundlePath "$result" \
    test-without-building
native_exit=$?
set -e

summary "Tests finished after $((SECONDS / 60)) minutes."

stage="verify XCTest result bundle"
xcrun xcresulttool get test-results summary --path "$result" > "$qa_root/result.json"
set +e
result_summary="$(python3 scripts/simulator_evidence.py verify "$qa_root/result.json" "$minimum_tests" 2>&1)"
result_exit=$?
set -e
summary "$result_summary"
summary "Scope: the app against its in-process preview server. Live data, real accounts, devices and signing are not covered."
# Never upload result bundles, generic attachments or diagnostics. On a failure,
# the exact synthetic checkpoint set may be partial and the original test gate still fails.
if [[ "${PUBLIC_JOURNEY_EVIDENCE:-false}" == "true" ]]; then
    stage="validate named preview screenshots"
    xcrun xcresulttool export attachments --path "$result" --output-path "$qa_root/attachments"
    set +e
    python3 scripts/app_evidence.py export "$qa_root/attachments" \
        "${RUNNER_TEMP:?runner temp required}/app-previews" "$qa_root/result.json" \
        "$sha" "$name" "$runtime" "$native_exit" "$minimum_tests"
    evidence_exit=$?
    set -e
    if [[ "$evidence_exit" -ne 0 ]]; then exit "$evidence_exit"; fi
fi
stage="require exact native test pass"
[[ "$native_exit" -eq 0 && "$result_exit" -eq 0 ]]
