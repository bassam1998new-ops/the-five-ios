#!/usr/bin/env bash
set -euo pipefail
start="$PWD"; temp="$RUNNER_TEMP/gallery"; out="$RUNNER_TEMP/native-review"
mkdir -p "$temp" "$out"
git merge-base --is-ancestor d1ec4391dd383450bf6b00b802c7979e9e96e98c HEAD
qa=b979828ff7d53694d2f4b20c8e012bd70498ca3c
git fetch --no-tags origin "$qa"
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
git show "$qa:scripts/simulator_evidence.py" > "$temp/selection.py"
xcrun simctl list devices available -j > "$temp/devices.json"
IFS=$'\t' read -r runtime name udid state < <(python3 "$temp/selection.py" select "$temp/devices.json")
echo "Capture destination: $name $runtime"
if [[ "$state" == Shutdown ]]; then xcrun simctl boot "$udid"; fi
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time 9:41 || true
for pair in original:961914983b79d6f4ab4104cedd3263c68bc55383 proposal:d1ec4391dd383450bf6b00b802c7979e9e96e98c; do
  phase="${pair%%:*}"; sha="${pair##*:}"
  git -C "$start" worktree add --detach "$temp/$phase" "$sha"
  cd "$temp/$phase"
  # Install the isolated UI-test target, never alter the application source or any package.
  git checkout "$qa" -- AppShell/AppShell.xcodeproj/project.pbxproj AppShell/AppShell.xcodeproj/xcshareddata/xcschemes/AppShell.xcscheme
  mkdir -p AppShell/UITests; cp "$start/qa-gallery/GalleryEvidenceTests.swift" AppShell/UITests/AppShellSmokeTests.swift
  git diff --exit-code "$sha" -- AppShell/Sources AppShell/Resources Packages
  if [[ "$phase" == proposal ]]; then git apply --check "$start/qa-gallery/proposal.patch"; git apply "$start/qa-gallery/proposal.patch"; fi
  # On both builds, seed exactly the same synthetic draft in the DEBUG gallery only.
  python3 - <<'PY'
from pathlib import Path
p = Path("Packages/DesignSystem/Sources/DesignSystem/Previews/ComponentsGallery.swift")
s = p.read_text(); key = '@State private var composerText = ""'
assert s.count(key) == 1
p.write_text(s.replace(key, '@State private var composerText = ProcessInfo.processInfo.environment["FIVE_REVIEW_DRAFT"] ?? ""'))
PY
  # Empty public simulator configuration; no account, provider, or signing credentials.
  bundle="$temp/$phase.xcresult"
  xcodebuild -quiet -project AppShell/AppShell.xcodeproj -scheme AppShell -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$temp/build-$phase" \
    -parallel-testing-enabled NO -only-testing:AppShellUITests/AppShellSmokeTests/testGallery \
    -resultBundlePath "$bundle" CODE_SIGNING_ALLOWED=NO SENTRY_DSN= POSTHOG_PROJECT_KEY= POSTHOG_HOST= test
  xcrun xcresulttool export attachments --path "$bundle" --output-path "$temp/export-$phase"
  python3 "$start/qa-gallery/export.py" "$temp/export-$phase" "$out/$phase"
  cd "$start"
done
python3 - "$out" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
files = list(p.rglob("*.png"))
if len(files) != 12 or sum(f.stat().st_size for f in files) > 12*1024**2:
    raise SystemExit("Refusing unexpected capture count or size >12 MiB.")
PY
printf '%s\n' "Source: $name; $runtime" "Original previous-agent gallery: 961914983b79d6f4ab4104cedd3263c68bc55383" "Proposal: d1ec4391dd383450bf6b00b802c7979e9e96e98c + isolated qa-gallery/proposal.patch (not merged)" "Composer: same synthetic draft seeded in both DEBUG galleries before focusing." "Only DEBUG design-system fixture data; not signed-in product screens." > "$out/README.txt"
