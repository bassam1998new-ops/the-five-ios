#!/usr/bin/env bash
set -euo pipefail
temp="$RUNNER_TEMP/switcher"; out="$RUNNER_TEMP/native-review"
mkdir -p "$temp" "$out"
best=$(python3 - <<'PY'
from pathlib import Path
import re
choices=[]
for path in Path("/Applications").glob("Xcode*.app"):
 m=re.match(r"Xcode[_-](\d+)[._](\d+)(?:[._](\d+))?\.app$",path.name)
 if m and int(m[1])>=26:
  choices.append((tuple(int(x or 0) for x in m.groups()),path))
print(max(choices)[1] if choices else "/Applications/Xcode.app")
PY
)
export DEVELOPER_DIR="$best/Contents/Developer"
xcodebuild -version
xcrun simctl list devices available -j > "$temp/devices.json"
IFS=$'\t' read -r runtime name udid state < <(python3 qa-gallery/select.py select "$temp/devices.json")
echo "Capture destination: $name $runtime"
printf '%s\n' "Source: $name; $runtime" "Gallery build: $(git rev-parse HEAD)" "DEBUG synthetic choices: HR and Workplace only. No account or permission proof." > "$out/README.txt"
if [[ "$state" == Shutdown ]]; then xcrun simctl boot "$udid"; fi
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time 9:41 || true
echo "Build and run one test target for both alternative switchers, scroll and keyboard checks"
status=0
xcodebuild -quiet -project AppShell/AppShell.xcodeproj -scheme AppShell -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$temp/build" \
    -parallel-testing-enabled NO -resultBundlePath "$temp/review.xcresult" \
    CODE_SIGNING_ALLOWED=NO SENTRY_DSN= POSTHOG_PROJECT_KEY= POSTHOG_HOST= test || status=$?
if [[ -d "$temp/review.xcresult" ]]; then
  xcrun xcresulttool get test-results summary --path "$temp/review.xcresult" > "$out/summary.json"
  xcrun xcresulttool export attachments --path "$temp/review.xcresult" --output-path "$temp/export"
  python3 qa-gallery/export.py "$temp/export" "$out" || status=1
fi
exit "$status"
