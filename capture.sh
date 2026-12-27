#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
udid=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
for runtime in sorted(devices,reverse=True):
    if ".iOS-" not in runtime or int(runtime.split(".iOS-")[1].split("-")[0])<26: continue
    for d in devices[runtime]:
        if d["name"].startswith("iPhone"):
            print(d["udid"])
            sys.exit(0)
sys.exit("Install an iOS 26+ iPhone Simulator runtime")')
if [[ ! -d Build/Derived/Build/Products/Debug-iphonesimulator/HelloBPN.app ]]; then
  xcodebuild -project HelloBPN.xcodeproj -scheme HelloBPN -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath Build/Derived CODE_SIGNING_ALLOWED=NO build
fi
echo "Booting $udid"
xcrun simctl boot "$udid" || xcrun simctl list devices booted | grep -F "$udid"
python3 -c 'import subprocess,sys; subprocess.run(["xcrun","simctl","bootstatus",sys.argv[1]],check=True,timeout=100)' "$udid" || sleep 5
xcrun simctl install "$udid" Build/Derived/Build/Products/Debug-iphonesimulator/HelloBPN.app
mkdir -p Screens
for i in 0 1 2 3 4; do
  SIMCTL_CHILD_HELLOBPN_PREVIEW="$i" xcrun simctl launch --terminate-running-process "$udid" com.example.hellobpn
  sleep 14
  xcrun simctl io "$udid" screenshot "Screens/$i.png"
done
