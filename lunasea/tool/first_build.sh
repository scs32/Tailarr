#!/bin/bash
# Build the app for an iPhone simulator, start it, and look whether it lives.
#
#   lunasea/tool/first_build.sh
#
# It ends with the app open in a simulator, and with pictures, the simulator's
# log and the crash reports in lunasea/build/first_build. It asks for no password,
# signs nothing and sends nothing to Apple. Apart from the pods it downloads
# nothing: what is missing on this Mac it names, with the command that helps.
#
# CI runs the same script (.github/workflows/ios-start.yml).
#   FLUTTER  another Flutter than ~/sdk/flutter-<the version in ci.yml>
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

APP=com.stephenspeicher.tailarr
OUT=$PWD/build/first_build
VERSION=$(sed -n 's/^  FLUTTER_VERSION: *//p' ../.github/workflows/ci.yml)
FLUTTER=${FLUTTER:-$HOME/sdk/flutter-$VERSION/bin/flutter}

say() { printf '\n== %s\n' "$*"; }
stop() { printf '\nIt stops here: %s\n' "$*" >&2; exit 1; }

# ── What this Mac needs ──────────────────────────────────────────────────────
missing=0
need() { missing=1; printf '\nMissing: %s\n    %s\n' "$1" "$2"; }

[ -x "$FLUTTER" ] || need "Flutter $VERSION" "It belongs in $FLUTTER (https://docs.flutter.dev/install/archive)."
command -v pod >/dev/null || need "CocoaPods" "brew install cocoapods"

xcode=$(xcode-select -p 2>/dev/null)
if [[ $xcode != *.app/Contents/Developer ]]; then
  if app=$(ls -d /Applications/Xcode*.app 2>/dev/null | tail -1) && [ -n "$app" ]; then
    need "Xcode is there, but this Mac doesn't use it yet" "sudo xcode-select -s '$app/Contents/Developer'"
  else
    need "Xcode" "App Store, \"Xcode\", Get. Or in the Terminal: mas install 497799835"
  fi
else
  # Without the licence xcodebuild says nothing else, so that comes first.
  if ! xcodebuild -license check >/dev/null 2>&1; then
    need "Nobody has accepted Xcode's licence" "sudo xcodebuild -license accept"
  elif ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    need "Xcode's own parts aren't installed yet" "sudo xcodebuild -runFirstLaunch"
  fi
  phone=$(xcrun simctl list devices available --json 2>/dev/null | /usr/bin/python3 -c '
import json, re, sys
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    ios = re.search(r"iOS-([0-9-]+)$", runtime)
    for one in devices if ios else []:
        if one["name"].startswith("iPhone"):
            found.append(([int(n) for n in ios[1].split("-")], one["name"] == "iPhone 17", one["udid"]))
print(max(found)[2] if found else "")' 2>/dev/null)
  [ -n "$phone" ] || need "An iPhone simulator" "xcodebuild -downloadPlatform iOS   (several gigabytes)"
fi
[ $missing = 0 ] || stop "do what is named above, then start this again."

say "$(xcodebuild -version | tr '\n' ' ')- $("$FLUTTER" --version | head -1)"

# ── Build ────────────────────────────────────────────────────────────────────
export PATH="$(dirname "$FLUTTER"):$PATH"
mkdir -p "$OUT"
find "$OUT" -mindepth 1 -xdev -delete

say "Packages and generated code"
flutter pub get --offline >"$OUT/packages.txt" 2>&1 ||
  stop "a package isn't on this Mac yet. Once: cd $PWD && $FLUTTER pub get"
dart run environment_config:generate >"$OUT/generate.txt" 2>&1 &&
  dart run build_runner build >>"$OUT/generate.txt" 2>&1 &&
  dart scripts/generate_localization.dart >>"$OUT/generate.txt" 2>&1 ||
  stop "the code couldn't be generated, see $OUT/generate.txt"

say "Pods"
(cd ios && pod install) >"$OUT/pods.txt" 2>&1 || { tail -30 "$OUT/pods.txt"; stop "pod install failed, see $OUT/pods.txt"; }

say "The app (the first time takes several minutes)"
flutter build ios --simulator --debug >"$OUT/build.txt" 2>&1 || { tail -60 "$OUT/build.txt"; stop "the build failed, see $OUT/build.txt"; }
cp -R build/ios/iphonesimulator/Runner.app "$OUT/Runner.app"

# ── Start ────────────────────────────────────────────────────────────────────
picture() { xcrun simctl io "$phone" screenshot "$OUT/$1.png" >/dev/null 2>&1 && echo "picture: $OUT/$1.png"; }

keep_log() {
  xcrun simctl spawn "$phone" log show --last 10m --style compact \
    --predicate 'process == "Runner" OR eventMessage CONTAINS "'$APP'"' >"$OUT/simulator.log" 2>&1
  find "$HOME/Library/Logs/DiagnosticReports" -name 'Runner*' -newer "$OUT/packages.txt" -exec cp {} "$OUT" \; 2>/dev/null
}

# start NAME: start the app, and look again after 20 seconds.
start() {
  local pid
  pid=$(xcrun simctl launch --terminate-running-process "$phone" $APP | sed -n "s/^$APP: //p")
  sleep 20
  picture "$1"
  if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
    keep_log
    tail -40 "$OUT/simulator.log"
    stop "the app closed by itself ($1). Log and crash report: $OUT"
  fi
  echo "alive after 20 seconds: $1 (process $pid)"
}

say "Start it"
xcrun simctl bootstatus "$phone" -b >"$OUT/simulator.txt" 2>&1 || stop "the simulator didn't start, see $OUT/simulator.txt"
xcrun simctl install "$phone" "$OUT/Runner.app" || stop "the app couldn't be installed"
start opened

say "The demo house, and the app's own code for the iPhone"
# Ends with what the test says: 0 or 1. 2 when Flutter never got to talk to the
# app, which can happen on a slow Mac: it builds, and then waits forever.
demo_house() {
  local demo built=0 seen=0 name
  # The test waits for each picture, so none may be there from before.
  find "$OUT" -maxdepth 1 -name '*.png' ! -name opened.png -delete
  # "expanded" says each line at once. On GitHub the default keeps them to the end.
  flutter test integration_test/demo_mode_test.dart -r expanded -d "$phone" --dart-define=CI=true --dart-define=PICTURES="$OUT" >"$OUT/demo.txt" 2>&1 &
  demo=$!
  SECONDS=0
  while kill -0 $demo 2>/dev/null; do
    # The test says "PICTURE <name>", and goes on when the picture is there.
    name=$(sed -n 's/^.*PICTURE \([a-z0-9-]*\).*$/\1/p' "$OUT/demo.txt" | sed -n "$((seen + 1))p")
    if [ -n "$name" ]; then
      # Not `grep -q`: it stops at the first hit, and with pipefail the broken
      # pipe behind it would count as an app that is gone.
      xcrun simctl spawn "$phone" launchctl list | grep "UIKitApplication:$APP" >/dev/null ||
        stop "the demo house was gone before its picture was taken ($name)"
      xcrun simctl io "$phone" screenshot "$OUT/.$name.png" >/dev/null 2>&1 &&
        mv "$OUT/.$name.png" "$OUT/$name.png" && echo "picture: $OUT/$name.png"
      seen=$((seen + 1))
    fi
    if [ $built = 0 ] && grep -q "Xcode build done" "$OUT/demo.txt"; then built=1; SECONDS=0; fi
    if ((SECONDS > (built ? 480 : 1200))); then
      kill $demo
      sleep 5
      kill -9 $demo 2>/dev/null
      wait $demo 2>/dev/null
      return 2
    fi
    sleep 1
  done
  wait $demo || return 1
}
demo_house
said=$?
if [ $said = 2 ]; then
  echo "Flutter built the demo house and didn't reach it. Once more."
  demo_house
  said=$?
fi
if [ $said != 0 ]; then
  keep_log
  grep -A12 'EXCEPTION CAUGHT' "$OUT/demo.txt" || tail -40 "$OUT/demo.txt"
  stop "the demo house didn't come up, see $OUT/demo.txt"
fi
[ -f "$OUT/demo.png" ] || stop "the demo house left no picture, see $OUT/demo.txt"

# The test takes the app away again.
xcrun simctl install "$phone" "$OUT/Runner.app" || stop "the app couldn't be installed again"
start again
keep_log
[ -n "${CI:-}" ] || open -a Simulator

say "It works: the app is open in the simulator. Pictures and log: $OUT"
