#!/bin/bash
# App Store screenshots (#69) from the debug build's demo mode: made-up
# notes in memory (Core/Sources/Demo), never the real store. Writes
# fastlane/screenshots (Mac, 2880 x 1800) and fastlane/screenshots-ios
# (6.9-inch iPhone, 13-inch iPad), all flattened to opaque PNGs.
# Run from the repository root after `mise exec -- tuist generate`.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dd=.build/screenshots
mac=fastlane/screenshots/en-US
ios=fastlane/screenshots-ios/en-US
mkdir -p "$mac" "$ios"

xcodebuild build -workspace Boopstash.xcworkspace -scheme Boopstash -destination 'platform=macOS' -derivedDataPath "$dd" -quiet
app="$dd/Build/Products/Debug/BoopStash.app"
# The default font and themes, for this run only: the debug build shares
# the installed app's preferences, which the shots must not show.
# DemoNotes.workbenchNote: the log lines the workbench shot's script runs on.
workbench_note=3
# Search by meaning on, whatever the installed app has it set to: the search
# shot is of its results.
defaults_args=(-editorFontFamily "" -editorFontSize 13 -editorLightTheme system -editorDarkTheme system -semanticSearch YES)
shoot_mac() { # note index, preview YES/NO, file, extra launch arguments
  local note="$1" preview="$2" file="$3"; shift 3
  osascript -e 'tell application id "com.lemehmet.boopstash" to quit' 2>/dev/null || true
  sleep 2
  open -n "$app" --args -BoopStashDemo YES -BoopStashDemoNote "$note" -previewShown "$preview" -previewSideBySide YES \
    "${defaults_args[@]}" "$@"
  sleep 11
  # The frontmost window of the shot's size: the workbench, when it is open.
  # It is the main window's size, so a workbench that did not open would
  # leave the main window to be taken in its place: there must be two.
  local windows
  windows="$(swift "$here/window-id.swift" | awk '$2==1440 && $3==900')"
  case " $* " in *" -BoopStashDemoWorkbench "*)
    if [ "$(printf '%s\n' "$windows" | grep -c .)" -ne 2 ]; then
      echo "take.sh: the workbench did not open for $file" >&2
      exit 1
    fi ;;
  esac
  read -r id _ <<<"$windows"
  screencapture -o -x -l "$id" "$mac/$file"
}
# Search by meaning and the script workbench first (App Review, 4.3):
# "invoice" finds the hosting bill, and a script's change is shown as a diff.
shoot_mac 7 NO 1-search.png -BoopStashDemoSearch invoice
shoot_mac "$workbench_note" NO 2-workbench.png -BoopStashDemoWorkbench YES
shoot_mac 2 YES 3-preview.png
shoot_mac 0 NO 4-json.png
shoot_mac 4 NO 5-code.png
osascript -e 'tell application id "com.lemehmet.boopstash" to quit' 2>/dev/null || true

shoot_ios() { # device name, file, extra launch arguments
  local name="$1" file="$2"; shift 2
  local udid
  udid="$(xcrun simctl list devices available | grep -F "$name (" | head -1 | grep -oE '[0-9A-F-]{36}')"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl ui "$udid" appearance dark
  xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  xcodebuild build -workspace Boopstash.xcworkspace -scheme BoopStashMobile -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$dd" -quiet
  xcrun simctl install "$udid" "$dd/Build/Products/Debug-iphonesimulator/BoopStash.app"
  # Let first-boot notifications pass before the shot.
  sleep 20
  xcrun simctl terminate "$udid" com.lemehmet.boopstash 2>/dev/null || true
  xcrun simctl launch "$udid" com.lemehmet.boopstash -BoopStashDemo YES "$@" >/dev/null
  sleep 6
  xcrun simctl io "$udid" screenshot --type=png "$ios/$file" >/dev/null
}
shoot_ios "iPhone 17 Pro Max" 1-iphone-list.png
# Search by meaning: "invoice" finds the hosting bill (App Review, 4.3).
shoot_ios "iPhone 17 Pro Max" 2-iphone-search.png -BoopStashDemoSearch invoice
shoot_ios "iPhone 17 Pro Max" 3-iphone-note.png -BoopStashDemoNote 0
shoot_ios "iPad Pro 13-inch (M5)" 4-ipad.png -BoopStashDemoNote 4

swift "$here/flatten.swift" "$mac"/*.png "$ios"/*.png
