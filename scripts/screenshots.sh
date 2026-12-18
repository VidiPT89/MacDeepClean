#!/bin/bash
# Takes the README screenshots from the real app: demo mode, dark theme, English.
# Needs Screen Recording permission for the terminal it runs in.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="docs/screenshots"
DERIVED="build/screenshots"
mkdir -p "$OUT"

xcodebuild -project MacDeepClean.xcodeproj -scheme MacDeepClean -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$DERIVED" build -quiet
APP="$DERIVED/Build/Products/Debug/MacDeepClean.app"

# Prints the id of the largest window of a process.
FINDER="$(mktemp -d)/window-id.swift"
cat > "$FINDER" <<'SWIFT'
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var best = (id: 0, area: 0.0)
for window in windows where window["kCGWindowOwnerPID"] as? Int == pid && window["kCGWindowLayer"] as? Int == 0 {
    let bounds = window["kCGWindowBounds"] as? [String: Double] ?? [:]
    let area = (bounds["Width"] ?? 0) * (bounds["Height"] ?? 0)
    if area > best.area { best = (window["kCGWindowNumber"] as? Int ?? 0, area) }
}
print(best.id)
SWIFT

shoot() { # shoot <file name> <module>
  open -n "$APP" --args -demo YES -skipOnboarding YES -scratchStorage YES \
    -language en -appearance dark -module "$2" -autoScan YES
  sleep 10
  local pid window
  pid="$(pgrep -n -f "$APP/Contents/MacOS/MacDeepClean")"
  window="$(swift "$FINDER" "$pid")"
  if [ "$window" = "0" ]; then
    kill "$pid"; echo "No window found for $2" >&2; exit 1
  fi
  screencapture -x -o -l "$window" "$OUT/$1.png"
  kill "$pid"
  sleep 2
  echo "$OUT/$1.png"
}

shoot smart-scan smartScan
shoot system-junk systemJunk
shoot duplicates duplicates
shoot disk-map diskMap
