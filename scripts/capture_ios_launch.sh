#!/usr/bin/env bash
# Run from apps/file_transfer on macOS, with Flutter, Xcode and an iOS runtime.
set -euo pipefail

output=${1:?Specify an output directory}
mkdir -p "$output"
flutter --no-version-check pub get --enforce-lockfile
# Xcode signs Simulator bundles locally and supplies the app's Keychain
# entitlements. Simulator signing does not use Apple distribution credentials.
flutter --no-version-check build ios --simulator --debug --no-pub
app=build/ios/iphonesimulator/Runner.app
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/read-screen.swift" <<'SWIFT'
import Foundation
import Vision

let image = URL(fileURLWithPath: CommandLine.arguments[1])
let request = VNRecognizeTextRequest()
try VNImageRequestHandler(url: image).perform([request])
let text = (request.results ?? [])
    .compactMap { $0.topCandidates(1).first?.string }
    .joined(separator: " ")
print(text)
SWIFT
swiftc "$scratch/read-screen.swift" -o "$scratch/read-screen"
{
  git rev-parse HEAD
  xcodebuild -version
  flutter --version
} > "$output/build.txt"

capture() (
  local filename=$1 expected=$2 pattern=$3
  local device
  device=$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
pattern = sys.argv[1]
runtimes = json.load(sys.stdin)["devices"]
for runtime, devices in reversed(list(runtimes.items())):
    for device in devices:
        if re.fullmatch(pattern, device["name"]):
            print(device["udid"])
            print(runtime, device["name"], file=sys.stderr)
            sys.exit(0)
sys.exit("No matching iOS simulator: " + pattern)
' "$pattern" 2> "$output/$filename.device.txt")
  xcrun simctl boot "$device"
  trap 'xcrun simctl shutdown "$device"' EXIT
  xcrun simctl bootstatus "$device" -b
  xcrun simctl ui "$device" appearance light
  xcrun simctl status_bar "$device" override --time '9:41' \
    --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active \
    --cellularBars 4 --batteryState discharging --batteryLevel 100
  xcrun simctl install "$device" "$app"
  for attempt in 1 2 3; do
    if xcrun simctl launch "$device" "$bundle_id" -AppleLanguages '(en)' -AppleLocale en_US; then
      break
    fi
    if [[ "$attempt" == 3 ]]; then
      xcrun simctl spawn "$device" log show --last 2m --style compact \
        --predicate "eventMessage CONTAINS '$bundle_id'" | tail -30
      exit 1
    fi
    sleep 8
  done
  local png="$output/$filename.png"
  local screen
  for attempt in 1 2 3 4; do
    sleep 10
    xcrun simctl io "$device" screenshot "$png"
    screen=$("$scratch/read-screen" "$png")
    if [[ "$screen" == *"Files between your devices"* && "$screen" != *"Apple Intelligence"* ]]; then
      break
    fi
    if [[ "$attempt" == 4 ]]; then
      echo "Ulash onboarding was not visible: $screen" >&2
      exit 1
    fi
  done
  actual=$(sips -g pixelWidth -g pixelHeight "$png" | awk '/pixelWidth:/{w=$2} /pixelHeight:/{print w "x" $2}')
  if [[ "$actual" != "$expected" ]]; then
    echo "Expected $expected, got $actual for $filename" >&2
    exit 1
  fi
  printf '%s %s\n' "$filename" "$actual" >> "$output/build.txt"
  shasum -a 256 "$png" >> "$output/build.txt"
)

capture iphone-6-9 1320x2868 'iPhone (16|17) Pro Max'
capture ipad-13 2064x2752 'iPad Pro 13-inch \(M[45]\)'
