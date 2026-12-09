#!/usr/bin/env bash
# Run from apps/file_transfer on macOS, with Flutter, Xcode and an iOS runtime.
set -euo pipefail

output=${1:?Specify an output directory}
target=${2:-onboarding}
mkdir -p "$output"
flutter --no-version-check pub get --enforce-lockfile

# Xcode signs Simulator bundles locally and supplies the app's Keychain
# entitlements. Simulator signing does not use Apple distribution credentials.
bundle_id=uz.ulash.app
if [[ "$target" == onboarding ]]; then
  flutter --no-version-check build ios --simulator --debug --no-pub
  app=build/ios/iphonesimulator/Runner.app
  bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
fi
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

capture_transfer() {
  local device=$1 png=$2 data_directory=
  local log="$scratch/flutter-capture.log" screen attempt
  xcrun simctl spawn "$device" defaults write NSGlobalDomain AppleLanguages -array en
  xcrun simctl spawn "$device" defaults write NSGlobalDomain AppleLocale -string en_US
  flutter --no-version-check test --no-pub --reporter expanded \
    --dart-define=ULASH_CAPTURE_TRANSFER=true -d "$device" \
    integration_test/transfer_screenshot_test.dart > "$log" 2>&1 &
  test_pid=$!
  for ((attempt = 0; attempt < 240; attempt++)); do
    if ! kill -0 "$test_pid" 2>/dev/null; then
      break
    fi
    if [[ -z "$data_directory" ]]; then
      data_directory=$(xcrun simctl get_app_container "$device" "$bundle_id" data 2>/dev/null || true)
    fi
    if [[ -n "$data_directory" && -f "$data_directory/tmp/ulash-transfer-screen-ready" ]]; then
      xcrun simctl io "$device" screenshot "$png"
      screen=$("$scratch/read-screen" "$png")
      if [[ "$screen" == *"Choose files"* && "$screen" != *"Apple Intelligence"* ]]; then
        touch "$data_directory/tmp/ulash-transfer-screen-captured"
        if wait "$test_pid"; then
          test_pid=
          return
        fi
        break
      fi
      echo "Transfer screen is not visible yet: $screen" >&2
    fi
    sleep 5
  done
  cat "$log" >&2
  return 1
}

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
  trap 'if [[ -n "${test_pid:-}" ]]; then kill "$test_pid" 2>/dev/null || true; fi; xcrun simctl shutdown "$device"' EXIT
  xcrun simctl bootstatus "$device" -b
  xcrun simctl ui "$device" appearance light
  xcrun simctl status_bar "$device" override --time '9:41' \
    --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active \
    --cellularBars 4 --batteryState discharging --batteryLevel 100
  local png="$output/$filename.png"
  if [[ "$target" == onboarding ]]; then
    capture_onboarding "$device" "$png"
  else
    capture_transfer "$device" "$png"
  fi
  local actual
  actual=$(sips -g pixelWidth -g pixelHeight "$png" | awk '/pixelWidth:/{w=$2} /pixelHeight:/{print w "x" $2}')
  if [[ "$actual" != "$expected" ]]; then
    echo "Expected $expected, got $actual for $filename" >&2
    exit 1
  fi
  printf '%s %s\n' "$filename" "$actual" >> "$output/build.txt"
  shasum -a 256 "$png" >> "$output/build.txt"
)

capture_onboarding() {
  local device=$1 png=$2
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
}

case "$target" in
  onboarding)
    capture iphone-6-9 1320x2868 'iPhone (16|17) Pro Max'
    capture ipad-13 2064x2752 'iPad Pro 13-inch \(M[45]\)'
    ;;
  iphone-medium)
    capture iphone-medium-transfer 1206x2622 'iPhone (16|17) Pro'
    ;;
  ipad-13)
    capture ipad-13-transfer 2064x2752 'iPad Pro 13-inch \(M[45]\)'
    ;;
  *)
    echo "Unknown screenshot target: $target" >&2
    exit 2
    ;;
esac
