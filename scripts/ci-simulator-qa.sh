#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
mode="${1:-single}"
batch=""
shard=""
case "$mode" in
    single)
        [[ "$#" -eq 0 ]] || exit 1
        qa_root="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/five-ios-qa.XXXXXX")"
        run_root="$qa_root"
        ;;
    prepare|batch)
        [[ "$#" -eq 2 && -z "${QA_PART:-}" ]] || exit 1
        if [[ "$mode" == prepare ]]; then
            shard="$2"
            [[ "$shard" == a || "$shard" == b ]] || exit 1
            python3 scripts/native_batch_plan.py verify
        else
            batch="$2"
            shard="$(python3 scripts/native_batch_plan.py shard "$batch")"
        fi
        qa_root="${RUNNER_TEMP:?runner temp required}/five-ios-native-$shard"
        if [[ "$mode" == prepare ]]; then
            mkdir "$qa_root"
            run_root="$qa_root"
        else
            run_root="$qa_root/$batch"
            mkdir "$run_root"
        fi
        ;;
    *) echo "Unknown native QA mode: $mode" >&2; exit 1 ;;
esac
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
if [[ "$mode" == batch ]]; then
    selector_text="$(python3 scripts/native_batch_plan.py selectors "$batch")"
    selected=()
    while IFS= read -r selector; do selected+=("$selector"); done <<< "$selector_text"
    minimum_tests="$(python3 scripts/native_batch_plan.py minimum "$batch")"
else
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
fi
stage="select simulator"
created_udid=""
finish() {
    local status=$?
    trap - EXIT
    if [[ -n "$created_udid" ]]; then
        xcrun simctl shutdown "$created_udid" || true
        if ! xcrun simctl delete "$created_udid"; then
            summary "Failed to remove the job-created simulator $created_udid."
            if [[ "$status" -eq 0 ]]; then status=1; fi
        fi
    fi
    if [[ "$status" -ne 0 ]]; then summary "Simulator QA failed at: $stage (exit $status)."; fi
    exit "$status"
}
trap finish EXIT
summary "### Unsigned, synthetic AppShell simulator QA"
summary "Checkout SHA: $sha"
summary "PR head SHA: ${PR_HEAD_SHA:-$sha}"
summary "$(xcodebuild -version | paste -sd ' ' -)"

if [[ "$mode" == batch ]]; then
    IFS=$'\t' read -r prepared_sha runtime name device_type < "$qa_root/prepared"
    [[ "$prepared_sha" == "$sha" && -n "$device_type" ]] || exit 1
    # A fresh, dedicated simulator for every batch; never reset another job or the host.
    udid="$(xcrun simctl create "Five QA $batch" "$device_type" "$runtime")"
    [[ "$udid" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]] || exit 1
    created_udid="$udid"
    state=Shutdown
    summary "Native batch: $batch"
else
    xcrun simctl list devices available -j > "$run_root/devices.json"
    selection="$(python3 scripts/simulator_evidence.py select "$run_root/devices.json")"
    IFS=$'\t' read -r runtime name udid state <<< "$selection"
    if [[ "$mode" == prepare ]]; then
        device_type="$(python3 - "$run_root/devices.json" "$runtime" "$udid" <<'PYTYPE'
import json, sys
devices = json.load(open(sys.argv[1], encoding="utf-8"))["devices"][sys.argv[2]]
device = next(device for device in devices if device["udid"] == sys.argv[3])
print(device["deviceTypeIdentifier"])
PYTYPE
)"
        [[ "$device_type" == com.apple.CoreSimulator.SimDeviceType.* ]] || exit 1
    fi
fi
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
if [[ "$mode" != batch ]]; then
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
fi

stage="install and launch app"
app="$qa_root/DerivedData/Build/Products/Debug-iphonesimulator/AppShell.app"
test -d "$app"
xcrun simctl install "$udid" "$app"
xcrun simctl launch "$udid" space.thefive.app
xcrun simctl terminate "$udid" space.thefive.app
summary "Simulator boot, app installation and process launch passed."
if [[ "$mode" == prepare ]]; then
    # Save the exact matching device type only after build, catalogs and launch succeed.
    xcrun simctl shutdown "$udid"
    printf '%s\t%s\t%s\t%s\n' "$sha" "$runtime" "$name" "$device_type" > "$qa_root/prepared"
    summary "Prepared a shared build for native shard $shard."
    exit 0
fi

stage="run unit and UI tests"
result="$run_root/Smoke.xcresult"
# Every test function in the app's own targets must run; a lost file cannot pass quietly.
if [[ "$mode" != batch ]]; then
    minimum_tests="$(grep -rhE '@Test|func test[A-Z]' "${test_files[@]}" | wc -l | tr -d ' ')"
fi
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
xcrun xcresulttool get test-results summary --path "$result" > "$run_root/result.json"
verification=verify
if [[ "$batch" == a-unit ]]; then verification=verify-exact; fi
set +e
result_summary="$(python3 scripts/simulator_evidence.py "$verification" "$run_root/result.json" "$minimum_tests" 2>&1)"
result_exit=$?
set -e
summary "$result_summary"
summary "Scope: the app against its in-process preview server. Live data, real accounts, devices and signing are not covered."
# Never upload result bundles, generic attachments or diagnostics. On a failure,
# the exact synthetic checkpoint set may be partial and the original test gate still fails.
if [[ "${PUBLIC_JOURNEY_EVIDENCE:-false}" == "true" ]]; then
    stage="validate named preview screenshots"
    xcrun xcresulttool export attachments --path "$result" --output-path "$run_root/attachments"
    unit_export=()
    # The optional unit-only receipt records the actual successful export above. With set -e,
    # an export failure stops here; an absent or nonempty directory without a manifest still fails.
    if [[ "$batch" == a-unit ]]; then unit_export=(--unit-export-succeeded); fi
    preview_target="${RUNNER_TEMP:?runner temp required}/app-previews"
    if [[ "$mode" == batch ]]; then preview_target="$preview_target-$batch"; fi
    set +e
    QA_BATCH="$batch" python3 scripts/app_evidence.py export "$run_root/attachments" \
        "$preview_target" "$run_root/result.json" \
        "$sha" "$name" "$runtime" "$native_exit" "$minimum_tests" ${unit_export[@]+"${unit_export[@]}"}
    evidence_exit=$?
    set -e
    if [[ "$evidence_exit" -ne 0 ]]; then exit "$evidence_exit"; fi
fi
stage="require exact native test pass"
[[ "$native_exit" -eq 0 && "$result_exit" -eq 0 ]]
