#!/bin/bash
# CI only. Boot a clean hosted iPhone Simulator and verify the first import.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/Build/Products/Debug-iphonesimulator/TrentoMove.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for os, group in devices.items() if ".iOS-" in os
           for d in group if d["name"].startswith("iPhone") and d["state"] == "Shutdown"))
')
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
pid=$(xcrun simctl launch "$device" "$bundle" | awk 'END {print $NF}')
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
db="$container/Library/Application Support/TrentoMove/transit.sqlite"
for attempt in {1..90}; do
  kill -0 "$pid"
  if [[ -s "$db" ]]; then
    sqlite3 -readonly "$db" 'SELECT count(*) FROM trips; SELECT count(*) FROM stops;'
    [[ $(sqlite3 -readonly "$db" 'SELECT count(*) FROM stop_times') -gt 0 ]]
    sleep 3
    kill -0 "$pid"
    echo "First launch and timetable import succeeded"
    exit 0
  fi
  sleep 1
done
echo "Timetable import timed out" >&2
exit 1
