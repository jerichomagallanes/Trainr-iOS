#!/usr/bin/env bash
# A hosted runner sometimes comes up with a simulator runtime installed but no
# device registered, and xcodebuild then fails with "Unable to find a device".
# This finds the device by name on the newest iOS runtime that can run it,
# creates it there when it is missing, boots it, waits until it is really
# ready, and prints its UDID.
#
# The newest runtime, so the tests run on the OS the selected Xcode builds for
# rather than on whichever older runtime the image happened to register the
# device on. "That can run it", because an image can also carry a runtime made
# for one new device only, with the same version number as the general one.
set -euo pipefail
name="${1:-iPhone 17 Pro}"

runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
name = sys.argv[1]
runtimes = [
    r for r in json.load(sys.stdin)["runtimes"]
    if r["platform"] == "iOS" and r.get("isAvailable")
    and any(t["name"] == name for t in r.get("supportedDeviceTypes", []))
]
if not runtimes: sys.exit(f"no iOS simulator runtime on this runner can run {name!r}")
runtimes.sort(key=lambda r: [int(n) for n in r["version"].split(".")])
print(runtimes[-1]["identifier"])' "$name")

udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name, runtime = sys.argv[1], sys.argv[2]
found = [d for d in json.load(sys.stdin)["devices"].get(runtime, []) if d["name"] == name]
print(found[0]["udid"] if found else "")' "$name" "$runtime")

if [ -z "$udid" ]; then
  devicetype=$(xcrun simctl list devicetypes -j | python3 -c '
import json, sys
name = sys.argv[1]
types = [t for t in json.load(sys.stdin)["devicetypes"] if t["name"] == name]
if not types: sys.exit(f"no simulator device type named {name!r}")
print(types[0]["identifier"])' "$name")
  echo "No '$name' simulator registered on $runtime; creating one" >&2
  udid=$(xcrun simctl create "$name" "$devicetype" "$runtime")
fi

xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null
echo "Simulator '$name' ready on $runtime: $udid" >&2
echo "$udid"
